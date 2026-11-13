import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../models/terminal_model.dart';
import '../printing/esc_pos.dart';
import '../services/cash_float_service.dart';
import '../services/print_gate.dart';
import '../services/receipt_service.dart';
import '../services/report_service.dart';
import '../services/terminal_service.dart';
import '../widgets/date_range_picker_popup.dart';
import '../widgets/thermal_receipt_preview.dart';

enum _ReportOption {
  todaysReport,
  productReport,
  terminalShiftReport,
  hourlyReport,
}

class _ReportNavMeta {
  final _ReportOption option;
  final String title;
  final String subtitle;
  final IconData icon;

  const _ReportNavMeta({
    required this.option,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

const List<_ReportNavMeta> _kReportOptions = [
  _ReportNavMeta(
    option: _ReportOption.todaysReport,
    title: "Today's Report",
    subtitle: 'Full daily sales & cash reconciliation across all terminals',
    icon: Icons.today_rounded,
  ),
  _ReportNavMeta(
    option: _ReportOption.productReport,
    title: 'Product Report',
    subtitle: 'Category-wise product sales, refunds & net quantities',
    icon: Icons.inventory_2_rounded,
  ),
  _ReportNavMeta(
    option: _ReportOption.terminalShiftReport,
    title: 'Terminal Shift Report',
    subtitle: 'Select a terminal to view & print its Terminal Z-Report',
    icon: Icons.point_of_sale_rounded,
  ),
  _ReportNavMeta(
    option: _ReportOption.hourlyReport,
    title: 'Hourly Report',
    subtitle: 'Hour-by-hour gross sales, GST, discounts, coupons & net sales',
    icon: Icons.schedule_rounded,
  ),
];

/// Dedicated Reports page accessible from header Settings → Reports.
///
/// Features a two-section layout:
/// - Left side: fixed list of report options (no dropdown)
/// - Right side: exact thermal receipt-style preview with vertical scroll & print
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final ScrollController _receiptScrollController = ScrollController();

  _ReportOption _selectedOption = _ReportOption.todaysReport;
  ReportHeaderInfo _headerInfo =
      const ReportHeaderInfo(businessName: 'IQ Restaurant POS');

  bool _isLoading = true;
  bool _isPrinting = false;
  String? _errorMessage;
  String _printedAtStamp = '';

  // ── Date Range Filter state ──
  late DateTime _startDate;
  late DateTime _endDate;

  // ── Today's Report state ──
  Map<String, dynamic>? _todaysSummary;

  // ── Product Report state ──
  String _productDate = '';
  List<Map<String, dynamic>> _productCategories = const [];
  Map<String, dynamic> _productSummary = const {};

  // ── Terminal Shift Report state ──
  TerminalModel? _selectedTerminal;
  Map<String, dynamic>? _terminalSummary;

  // ── Hourly Report state ──
  String _hourlyDate = '';
  List<Map<String, dynamic>> _hourlyRows = const [];
  Map<String, dynamic> _hourlySummary = const {};

  String _formatDateYMD(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _formatDateDMY(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$d-$m-$y';
  }

  String get _dateRangeQueryStart => _formatDateYMD(_startDate);
  String get _dateRangeQueryEnd => _formatDateYMD(_endDate);
  bool get _isMultiDayRange => _dateRangeQueryStart != _dateRangeQueryEnd;
  String get _dateDisplayLabel => _isMultiDayRange
      ? '${_formatDateDMY(_startDate)}  →  ${_formatDateDMY(_endDate)}'
      : _formatDateDMY(_startDate);

  String get _todayDateStr => ReportService.formatLocalDate(DateTime.now());

  Future<void> _pickDateRange() async {
    final picked = await showDialog<DateTimeRange>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: CompactDateRangePickerPopup(
          initialStartDate: _startDate,
          initialEndDate: _endDate,
        ),
      ),
    );

    if (picked == null) return;
    setState(() {
      _startDate = picked.start;
      _endDate = picked.end;
    });
    await _refreshCurrentReport();
  }

  String _formatNowStamp() {
    final now = DateTime.now();
    final d = ReportService.formatLocalDate(now);
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return '$d $hh:$mm';
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _startDate = DateTime(now.year, now.month, now.day);
    _endDate = DateTime(now.year, now.month, now.day);
    _printedAtStamp = _formatNowStamp();
    _initScreen();
  }

  @override
  void dispose() {
    _receiptScrollController.dispose();
    super.dispose();
  }

  Future<void> _initScreen() async {
    await Future.wait([
      _loadHeaderInfo(),
      _loadTodaysReport(),
    ]);
  }

  Future<void> _loadHeaderInfo() async {
    final info = await ReceiptService.resolveReportHeaderInfo();
    if (!mounted) return;
    setState(() => _headerInfo = info);
  }

  // ══════════════════════════════════════════════════════
  //  REPORT LOADERS
  // ══════════════════════════════════════════════════════

  Future<void> _loadTodaysReport() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _printedAtStamp = _formatNowStamp();
    });

    final res = await ReportService.instance.fetchTodaysReport(
      startDate: _dateRangeQueryStart,
      endDate: _dateRangeQueryEnd,
    );
    if (!mounted) return;

    if (res['success'] == true && res['summary'] is Map) {
      setState(() {
        _isLoading = false;
        _todaysSummary = Map<String, dynamic>.from(res['summary'] as Map);
      });
    } else {
      setState(() {
        _isLoading = false;
        _todaysSummary = null;
        _errorMessage =
            res['message']?.toString() ?? "Failed to load Today's Report.";
      });
    }
  }

  Future<void> _loadProductReport() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _printedAtStamp = _formatNowStamp();
    });

    final res = await ReportService.instance.fetchProductReport(
      startDate: _dateRangeQueryStart,
      endDate: _dateRangeQueryEnd,
    );
    if (!mounted) return;

    if (res['success'] == true) {
      final rawCats = res['categories'] as List? ?? [];
      final cats = rawCats
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final rawSum = res['summary'];
      final sum =
          rawSum is Map ? Map<String, dynamic>.from(rawSum) : <String, dynamic>{};

      setState(() {
        _isLoading = false;
        _productDate = res['date']?.toString() ?? _dateDisplayLabel;
        _productCategories = cats;
        _productSummary = sum;
      });
    } else {
      setState(() {
        _isLoading = false;
        _productCategories = const [];
        _productSummary = const {};
        _errorMessage =
            res['message']?.toString() ?? 'Failed to load Product Report.';
      });
    }
  }

  Future<void> _loadHourlyReport() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _printedAtStamp = _formatNowStamp();
    });

    final res = await ReportService.instance.fetchHourlyReport(
      startDate: _dateRangeQueryStart,
      endDate: _dateRangeQueryEnd,
    );
    if (!mounted) return;

    if (res['success'] == true) {
      final rawHours = res['hours'] as List? ?? [];
      final hours = rawHours
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((h) => AppConstants.parseInt(h['order_count']) > 0)
          .toList();
      final rawSum = res['summary'];
      final sum =
          rawSum is Map ? Map<String, dynamic>.from(rawSum) : <String, dynamic>{};

      setState(() {
        _isLoading = false;
        _hourlyDate = res['date']?.toString() ?? _dateDisplayLabel;
        _hourlyRows = hours;
        _hourlySummary = sum;
      });
    } else {
      setState(() {
        _isLoading = false;
        _hourlyRows = const [];
        _hourlySummary = const {};
        _errorMessage =
            res['message']?.toString() ?? 'Failed to load Hourly Report.';
      });
    }
  }

  Future<void> _loadTerminalShiftReport(TerminalModel terminal) async {
    if (!mounted) return;
    setState(() {
      _selectedTerminal = terminal;
      _isLoading = true;
      _errorMessage = null;
      _printedAtStamp = _formatNowStamp();
    });

    final startStr = _dateRangeQueryStart;
    final endStr = _dateRangeQueryEnd;
    final res = await CashFloatService.instance.fetchTerminalShiftReport(
      startDate: startStr,
      endDate: endStr,
      terminalId: terminal.id,
    );
    if (!mounted) return;

    if (res['success'] != true) {
      setState(() {
        _isLoading = false;
        _terminalSummary = null;
        _errorMessage = res['message']?.toString() ??
            'Failed to load Terminal Shift Report.';
      });
      return;
    }

    Map<String, dynamic>? selectedTermMap;
    if (res['selected_terminal'] is Map) {
      selectedTermMap =
          Map<String, dynamic>.from(res['selected_terminal'] as Map);
    } else if (res['terminals'] is List) {
      for (final t in (res['terminals'] as List).whereType<Map>()) {
        if (AppConstants.parseInt(t['terminal_id']) == terminal.id) {
          selectedTermMap = Map<String, dynamic>.from(t);
          break;
        }
      }
    }

    if (selectedTermMap == null) {
      setState(() {
        _isLoading = false;
        _terminalSummary = null;
        _errorMessage =
            'No terminal shift report data found for ${terminal.terminalName}.';
      });
      return;
    }

    final rawShifts = res['shifts'] as List? ??
        (selectedTermMap['shifts'] as List? ?? const []);
    final shifts = rawShifts
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    Map<String, dynamic>? summary;
    if (shifts.length == 1) {
      final shiftId = AppConstants.parseInt(shifts.first['id']);
      if (shiftId > 0) {
        summary = await CashFloatService.instance.fetchShiftSummary(
          shiftId,
          terminalId: terminal.id,
        );
      }
    }

    if (!mounted) return;

    final dateRangeLabel = _isMultiDayRange ? '$startStr to $endStr' : startStr;
    summary ??= _buildTerminalSummaryFromReport(
      terminal: terminal,
      selectedTerminal: selectedTermMap,
      shifts: shifts,
      dateRangeLabel: dateRangeLabel,
    );

    setState(() {
      _isLoading = false;
      _terminalSummary = summary;
    });
  }

  Map<String, dynamic> _buildTerminalSummaryFromReport({
    required TerminalModel terminal,
    required Map<String, dynamic> selectedTerminal,
    required List<Map<String, dynamic>> shifts,
    required String dateRangeLabel,
  }) {
    final rawSum = selectedTerminal['summary'];
    final sum = rawSum is Map
        ? Map<String, dynamic>.from(rawSum)
        : <String, dynamic>{};

    final anyOpen = shifts.any((s) => s['status']?.toString() == 'Open');
    final shiftNumber = shifts.isEmpty
        ? 'NO SHIFTS ($dateRangeLabel)'
        : (shifts.length == 1
            ? (shifts.first['shift_number']?.toString() ?? dateRangeLabel)
            : 'ALL SHIFTS (${shifts.length})');

    String? openedAt;
    String? closedAt;
    String openedBy = 'Staff';
    String closedBy = anyOpen ? 'Active' : 'Staff';
    if (shifts.isNotEmpty) {
      openedAt = shifts.last['opened_at']?.toString();
      openedBy = shifts.last['opened_by_username']?.toString() ?? 'Staff';
      if (!anyOpen) {
        closedAt = shifts.first['closed_at']?.toString();
        closedBy = shifts.first['closed_by_username']?.toString() ?? 'Staff';
      }
    }

    double? actualCash;
    double? discrepancy;
    if (!anyOpen && shifts.isNotEmpty && terminal.isPrimary) {
      var actSum = 0.0;
      var discSum = 0.0;
      var allHaveActual = true;
      for (final s in shifts) {
        if (s['actual_cash'] == null) {
          allHaveActual = false;
          break;
        }
        actSum += AppConstants.parseDouble(s['actual_cash']);
        discSum += AppConstants.parseDouble(s['discrepancy']);
      }
      if (allHaveActual) {
        actualCash = double.parse(actSum.toStringAsFixed(2));
        discrepancy = double.parse(discSum.toStringAsFixed(2));
      }
    }

    return {
      ...sum,
      'shift_number': shiftNumber,
      'terminal_id': terminal.id,
      'terminal_name':
          selectedTerminal['terminal_name']?.toString() ?? terminal.terminalName,
      'terminal_type':
          selectedTerminal['terminal_type']?.toString() ?? terminal.terminalType,
      'is_terminal_report': true,
      'status': shifts.isEmpty ? 'Closed' : (anyOpen ? 'Open' : 'Closed'),
      'opened_at': openedAt ?? '$_dateRangeQueryStart 00:00:00',
      'closed_at': closedAt,
      'opened_by': openedBy,
      'closed_by': closedBy,
      'actual_cash': actualCash,
      'discrepancy': discrepancy,
    };
  }

  // ══════════════════════════════════════════════════════
  //  OPTION SELECTION & TERMINAL DIALOG
  // ══════════════════════════════════════════════════════

  Future<void> _onSelectOption(_ReportOption option) async {
    if (option == _ReportOption.terminalShiftReport) {
      setState(() {
        _selectedOption = option;
        _errorMessage = null;
      });
      await _openTerminalSelectionDialog();
      return;
    }

    setState(() {
      _selectedOption = option;
      _errorMessage = null;
    });

    if (_receiptScrollController.hasClients) {
      _receiptScrollController.jumpTo(0);
    }

    switch (option) {
      case _ReportOption.todaysReport:
        await _loadTodaysReport();
      case _ReportOption.productReport:
        await _loadProductReport();
      case _ReportOption.hourlyReport:
        await _loadHourlyReport();
      case _ReportOption.terminalShiftReport:
        break;
    }
  }

  Future<void> _openTerminalSelectionDialog() async {
    final chosen = await showDialog<TerminalModel>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _SelectTerminalDialog(
        initiallySelectedId: _selectedTerminal?.id,
      ),
    );

    if (chosen != null && mounted) {
      if (_receiptScrollController.hasClients) {
        _receiptScrollController.jumpTo(0);
      }
      await _loadTerminalShiftReport(chosen);
    }
  }

  Future<void> _refreshCurrentReport() async {
    await _loadHeaderInfo();
    if (!mounted) return;
    switch (_selectedOption) {
      case _ReportOption.todaysReport:
        await _loadTodaysReport();
      case _ReportOption.productReport:
        await _loadProductReport();
      case _ReportOption.terminalShiftReport:
        if (_selectedTerminal != null) {
          await _loadTerminalShiftReport(_selectedTerminal!);
        } else {
          await _openTerminalSelectionDialog();
        }
      case _ReportOption.hourlyReport:
        await _loadHourlyReport();
    }
  }

  // ══════════════════════════════════════════════════════
  //  RECEIPT LINE GENERATION & PRINTING
  // ══════════════════════════════════════════════════════

  bool get _hasReportData {
    switch (_selectedOption) {
      case _ReportOption.todaysReport:
        return _todaysSummary != null;
      case _ReportOption.productReport:
        return _productDate.isNotEmpty;
      case _ReportOption.terminalShiftReport:
        return _terminalSummary != null;
      case _ReportOption.hourlyReport:
        return _hourlyDate.isNotEmpty;
    }
  }

  List<ThermalReceiptLine> _buildPreviewLines() {
    switch (_selectedOption) {
      case _ReportOption.todaysReport:
        if (_todaysSummary == null) return const [];
        return buildShiftZReportLines(
          businessName: _headerInfo.businessName,
          addrLine1: _headerInfo.addrLine1,
          phoneNumber: _headerInfo.phoneNumber,
          summary: _todaysSummary!,
          paperSize: _headerInfo.paperSize,
          includeDetailedRevenue: true,
        );
      case _ReportOption.productReport:
        if (_productDate.isEmpty) return const [];
        return buildProductReportLines(
          businessName: _headerInfo.businessName,
          addrLine1: _headerInfo.addrLine1,
          phoneNumber: _headerInfo.phoneNumber,
          targetDate: _productDate,
          categories: _productCategories,
          summary: _productSummary,
          paperSize: _headerInfo.paperSize,
          printedAt: _printedAtStamp,
        );
      case _ReportOption.terminalShiftReport:
        if (_terminalSummary == null) return const [];
        return buildShiftZReportLines(
          businessName: _headerInfo.businessName,
          addrLine1: _headerInfo.addrLine1,
          phoneNumber: _headerInfo.phoneNumber,
          summary: _terminalSummary!,
          paperSize: _headerInfo.paperSize,
          includeDetailedRevenue: true,
        );
      case _ReportOption.hourlyReport:
        if (_hourlyDate.isEmpty) return const [];
        return buildHourlyReportLines(
          businessName: _headerInfo.businessName,
          addrLine1: _headerInfo.addrLine1,
          phoneNumber: _headerInfo.phoneNumber,
          targetDate: _hourlyDate,
          hours: _hourlyRows,
          summary: _hourlySummary,
          paperSize: _headerInfo.paperSize,
          printedAt: _printedAtStamp,
        );
    }
  }

  Future<void> _handlePrint() async {
    if (!ReceiptService.canPrintHere) {
      PrintGate.explain(context);
      return;
    }
    if (!_hasReportData || _isPrinting) return;

    setState(() => _isPrinting = true);
    final res = switch (_selectedOption) {
      _ReportOption.todaysReport =>
        await ReceiptService.printShiftZReportResult(
          summary: _todaysSummary!,
          includeDetailedRevenue: true,
        ),
      _ReportOption.productReport =>
        await ReceiptService.printProductReportResult(
          targetDate: _productDate,
          categories: _productCategories,
          summary: _productSummary,
          printedAt: _printedAtStamp,
        ),
      _ReportOption.terminalShiftReport =>
        await ReceiptService.printShiftZReportResult(
          summary: _terminalSummary!,
          includeDetailedRevenue: true,
        ),
      _ReportOption.hourlyReport =>
        await ReceiptService.printHourlyReportResult(
          targetDate: _hourlyDate,
          hours: _hourlyRows,
          summary: _hourlySummary,
          printedAt: _printedAtStamp,
        ),
    };

    if (!mounted) return;
    setState(() => _isPrinting = false);

    final meta = _kReportOptions.firstWhere((e) => e.option == _selectedOption);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.success
              ? '${meta.title} sent to ${res.printerName ?? 'printer'}.'
              : (res.error ??
                  'Could not print ${meta.title}. Verify printer connectivity.'),
        ),
        backgroundColor:
            res.success ? AppConstants.posGreen : AppConstants.posRed,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ══════════════════════════════════════════════════════
  //  UI LAYOUT
  // ══════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppConstants.posBackground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 720;
          if (!isWide) {
            return Column(
              children: [
                _buildOptionsStrip(),
                _buildRightHeader(),
                Expanded(child: _buildPreviewBody()),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 288,
                      child: _buildLeftHeader(),
                    ),
                    Expanded(
                      child: _buildRightHeader(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildLeftOptionsBody(),
                    Expanded(child: _buildPreviewBody()),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLeftHeader() {
    return Container(
      key: const Key('reports_left_header'),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          right: BorderSide(color: AppConstants.posBorder),
          bottom: BorderSide(color: AppConstants.posBorder),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppConstants.posGreenLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppConstants.posGreenBorder),
            ),
            child: const Icon(
              Icons.summarize_rounded,
              color: AppConstants.posGreenDark,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reports',
                  style: GoogleFonts.inter(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppConstants.posTextDark,
                  ),
                ),
                Text(
                  'Select a report to preview',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: AppConstants.posTextLight,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeftOptionsBody() {
    return Container(
      width: 288,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          right: BorderSide(color: AppConstants.posBorder),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: _kReportOptions.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) =>
                  _buildOptionTile(_kReportOptions[index]),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFF9FAFB),
              border: Border(top: BorderSide(color: AppConstants.posBorder)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_rounded,
                  size: 14,
                  color: AppConstants.posTextMedium,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'System Date: $_todayDateStr',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posTextMedium,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOptionsStrip() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppConstants.posBorder)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final meta in _kReportOptions) ...[
              _buildCompactOptionChip(meta),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCompactOptionChip(_ReportNavMeta meta) {
    final isSelected = _selectedOption == meta.option;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _onSelectOption(meta.option),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color:
                isSelected ? AppConstants.posGreenLight : const Color(0xFFF9FAFB),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? AppConstants.posGreen
                  : AppConstants.posBorderMedium,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                meta.icon,
                size: 17,
                color: isSelected
                    ? AppConstants.posGreenDark
                    : AppConstants.posTextMedium,
              ),
              const SizedBox(width: 8),
              Text(
                meta.title,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected
                      ? AppConstants.posGreenDark
                      : AppConstants.posTextDark,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOptionTile(_ReportNavMeta meta) {
    final isSelected = _selectedOption == meta.option;
    final showTerminalTag = meta.option == _ReportOption.terminalShiftReport &&
        _selectedTerminal != null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _onSelectOption(meta.option),
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isSelected ? AppConstants.posGreenLight : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppConstants.posGreen : AppConstants.posBorder,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppConstants.posGreen
                      : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  meta.icon,
                  size: 19,
                  color: isSelected ? Colors.white : AppConstants.posTextMedium,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meta.title,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isSelected
                            ? AppConstants.posGreenDark
                            : AppConstants.posTextDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta.subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        height: 1.35,
                        color: AppConstants.posTextLight,
                      ),
                    ),
                    if (showTerminalTag) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: AppConstants.posGreenBorder),
                        ),
                        child: Text(
                          '${_selectedTerminal!.terminalName} (${_selectedTerminal!.terminalType})',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.posGreenDark,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateRangeSelector() {
    final hasRange = _isMultiDayRange;
    final label = _dateDisplayLabel;

    return MouseRegion(
      cursor: _isLoading ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: _isLoading ? null : _pickDateRange,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: hasRange ? AppConstants.posGreenLight : AppConstants.posSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: hasRange
                  ? AppConstants.posGreenBorder
                  : AppConstants.posBorderMedium,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.date_range_rounded,
                size: 15,
                color: AppConstants.posGreenDark,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: hasRange ? FontWeight.w600 : FontWeight.w500,
                  color: hasRange ? AppConstants.posTextDark : AppConstants.posTextMedium,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: AppConstants.posGreenDark,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRightHeader() {
    final activeMeta =
        _kReportOptions.firstWhere((e) => e.option == _selectedOption);

    return Container(
      key: const Key('reports_right_header'),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppConstants.posBorder)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      activeMeta.title,
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppConstants.posGreenLight,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppConstants.posGreenBorder),
                      ),
                      child: Text(
                        _headerInfo.paperSize == PaperSize.mm58
                            ? '58mm Receipt Format'
                            : '80mm Receipt Format',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppConstants.posGreenDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _selectedOption == _ReportOption.terminalShiftReport &&
                          _selectedTerminal != null
                      ? 'Terminal: ${_selectedTerminal!.terminalName} (${_selectedTerminal!.terminalType})  •  Date: $_dateDisplayLabel'
                      : 'Date: $_dateDisplayLabel  •  Receipt Preview',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppConstants.posTextLight,
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_selectedOption == _ReportOption.terminalShiftReport)
                  SizedBox(
                    height: 40,
                    child: OutlinedButton.icon(
                      onPressed:
                          _isLoading ? null : _openTerminalSelectionDialog,
                      icon: const Icon(Icons.devices_rounded, size: 17),
                      label: Text(
                        _selectedTerminal == null
                            ? 'Select Terminal'
                            : 'Change Terminal',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppConstants.posTextDark,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        side: const BorderSide(
                            color: AppConstants.posBorderMedium),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                _buildDateRangeSelector(),
                SizedBox(
                  height: 40,
                  child: OutlinedButton.icon(
                    onPressed: _isLoading ? null : _refreshCurrentReport,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: Text(
                      'Refresh',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppConstants.posGreenDark,
                      backgroundColor: AppConstants.posGreenLight,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      side: const BorderSide(color: AppConstants.posGreenBorder),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: ElevatedButton.icon(
                    onPressed: (_hasReportData && !_isLoading && !_isPrinting)
                        ? _handlePrint
                        : null,
                    icon: _isPrinting
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.print_rounded, size: 17),
                    label: Text(
                      _isPrinting ? 'Printing...' : 'Print Report',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppConstants.posGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppConstants.posGreen),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppConstants.posBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 40,
                color: AppConstants.posRed,
              ),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.posTextDark,
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _refreshCurrentReport,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.posGreen,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_selectedOption == _ReportOption.terminalShiftReport &&
        (_selectedTerminal == null || _terminalSummary == null)) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppConstants.posBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.point_of_sale_rounded,
                  color: AppConstants.posGreenDark,
                  size: 28,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Select a Terminal',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppConstants.posTextDark,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Choose a Primary or Sub terminal to load its Terminal Shift Z-Report for $_dateDisplayLabel.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: AppConstants.posTextLight,
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _openTerminalSelectionDialog,
                icon: const Icon(Icons.devices_rounded, size: 18),
                label: Text(
                  'Choose Terminal',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.posGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final lines = _buildPreviewLines();
    if (lines.isEmpty) {
      return Center(
        child: Text(
          'No report data available.',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: AppConstants.posTextLight,
          ),
        ),
      );
    }

    return ThermalReceiptPreview(
      lines: lines,
      paperSize: _headerInfo.paperSize,
      scrollController: _receiptScrollController,
    );
  }
}

/// Dialog shown when the user selects **Terminal Shift Report** to choose
/// which terminal's Z-Report to display.
class _SelectTerminalDialog extends StatefulWidget {
  final int? initiallySelectedId;

  const _SelectTerminalDialog({this.initiallySelectedId});

  @override
  State<_SelectTerminalDialog> createState() => _SelectTerminalDialogState();
}

class _SelectTerminalDialogState extends State<_SelectTerminalDialog> {
  bool _loading = true;
  String? _error;
  List<TerminalModel> _terminals = const [];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final res =
        await TerminalService.instance.fetchTerminals(includeInactive: true);
    if (!mounted) return;

    if (res['success'] == true) {
      final list = (res['terminals'] as List?)
              ?.whereType<TerminalModel>()
              .toList() ??
          <TerminalModel>[];
      setState(() {
        _loading = false;
        _terminals = list;
      });
    } else {
      final fallback =
          (res['terminals'] as List?)?.whereType<TerminalModel>().toList() ??
              <TerminalModel>[];
      setState(() {
        _loading = false;
        _terminals = fallback;
        _error = fallback.isEmpty
            ? (res['message']?.toString() ?? 'Could not load terminals.')
            : null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 16, 14),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppConstants.posBorder),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppConstants.posGreenLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.devices_rounded,
                      color: AppConstants.posGreenDark,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Select Terminal',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppConstants.posTextDark,
                          ),
                        ),
                        Text(
                          'Choose a terminal to view its Terminal Shift Report',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppConstants.posTextLight,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppConstants.posGreen,
                        ),
                      ),
                    )
                  : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  color: AppConstants.posRed,
                                ),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: _fetch,
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                label: const Text('Retry'),
                              ),
                            ],
                          ),
                        )
                      : _terminals.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(28),
                              child: Text(
                                'No terminals configured.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  color: AppConstants.posTextLight,
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(16),
                              itemCount: _terminals.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (context, index) {
                                final term = _terminals[index];
                                final isCurrent =
                                    widget.initiallySelectedId == term.id;
                                return Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: () =>
                                        Navigator.of(context).pop(term),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? AppConstants.posGreenLight
                                            : const Color(0xFFF9FAFB),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isCurrent
                                              ? AppConstants.posGreen
                                              : AppConstants.posBorder,
                                          width: isCurrent ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            term.isPrimary
                                                ? Icons.point_of_sale_rounded
                                                : Icons.tablet_mac_rounded,
                                            size: 20,
                                            color: term.isPrimary
                                                ? AppConstants.posGreenDark
                                                : const Color(0xFF1D4ED8),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  term.terminalName,
                                                  style: GoogleFonts.inter(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppConstants
                                                        .posTextDark,
                                                  ),
                                                ),
                                                Text(
                                                  'Code: ${term.terminalCode}',
                                                  style: GoogleFonts.inter(
                                                    fontSize: 11.5,
                                                    color: AppConstants
                                                        .posTextLight,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: term.isPrimary
                                                  ? AppConstants.posGreenLight
                                                  : const Color(0xFFEFF6FF),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: term.isPrimary
                                                    ? AppConstants
                                                        .posGreenBorder
                                                    : const Color(0xFFBFDBFE),
                                              ),
                                            ),
                                            child: Text(
                                              term.terminalType,
                                              style: GoogleFonts.inter(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: term.isPrimary
                                                    ? AppConstants.posGreenDark
                                                    : const Color(0xFF1D4ED8),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          const Icon(
                                            Icons.chevron_right_rounded,
                                            color: AppConstants.posTextMedium,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: AppConstants.posBorder),
                ),
              ),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600,
                      color: AppConstants.posTextMedium,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

