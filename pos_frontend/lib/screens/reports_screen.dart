import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_constants.dart';
import '../printing/esc_pos.dart';
import '../services/print_gate.dart';
import '../services/receipt_service.dart';
import '../services/report_service.dart';
import '../widgets/date_range_picker_popup.dart';
import '../widgets/thermal_receipt_preview.dart';

enum _ReportOption {
  todaysReport,
  productReport,
  categoryReport,
  hourlyReport,
  productWithModifierReport,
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
    option: _ReportOption.categoryReport,
    title: 'Category Report',
    subtitle: 'Continuous product sales & returns list with overall totals',
    icon: Icons.category_rounded,
  ),
  _ReportNavMeta(
    option: _ReportOption.hourlyReport,
    title: 'Hourly Report',
    subtitle: 'Hour-by-hour gross sales, GST, discounts, coupons & net sales',
    icon: Icons.schedule_rounded,
  ),
  _ReportNavMeta(
    option: _ReportOption.productWithModifierReport,
    title: 'Product with Modifier Report',
    subtitle: 'Product & modifier sales breakdown by date with receipt preview',
    icon: Icons.tune_rounded,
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
  late DateTime _pmSelectedDate;

  // ── Today's Report state ──
  Map<String, dynamic>? _todaysSummary;

  // ── Product Report state ──
  String _productDate = '';
  List<Map<String, dynamic>> _productCategories = const [];
  Map<String, dynamic> _productSummary = const {};

  // ── Category Report state ──
  String _categoryDate = '';
  List<Map<String, dynamic>> _categoryCategories = const [];
  Map<String, dynamic> _categorySummary = const {};

  // ── Hourly Report state ──
  String _hourlyDate = '';
  List<Map<String, dynamic>> _hourlyRows = const [];
  Map<String, dynamic> _hourlySummary = const {};

  // ── Product with Modifier Report state ──
  String _pmReportDateLabel = '';
  List<Map<String, dynamic>> _pmNormalProducts = const [];
  List<Map<String, dynamic>> _pmComboProducts = const [];
  Map<String, dynamic> _pmSummary = const {};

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
  bool get _isSingleDateReport =>
      _selectedOption == _ReportOption.productWithModifierReport;
  bool get _isMultiDayRange =>
      !_isSingleDateReport && _dateRangeQueryStart != _dateRangeQueryEnd;
  String get _dateDisplayLabel {
    if (_isSingleDateReport) return _formatDateDMY(_pmSelectedDate);
    return _isMultiDayRange
        ? '${_formatDateDMY(_startDate)}  →  ${_formatDateDMY(_endDate)}'
        : _formatDateDMY(_startDate);
  }

  String get _todayDateStr => ReportService.formatLocalDate(DateTime.now());

  Future<void> _pickDateRange() async {
    final isSingle = _isSingleDateReport;
    final picked = await showDialog<DateTimeRange>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: CompactDateRangePickerPopup(
          initialStartDate: isSingle ? _pmSelectedDate : _startDate,
          initialEndDate: isSingle ? _pmSelectedDate : _endDate,
          singleDateOnly: isSingle,
        ),
      ),
    );

    if (picked == null) return;
    setState(() {
      if (isSingle) {
        _pmSelectedDate = picked.start;
      } else {
        _startDate = picked.start;
        _endDate = picked.end;
      }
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
    _pmSelectedDate = DateTime(now.year, now.month, now.day);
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

  Future<void> _loadCategoryReport() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _printedAtStamp = _formatNowStamp();
    });

    final res = await ReportService.instance.fetchCategoryReport(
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
        _categoryDate = res['date']?.toString() ?? _dateDisplayLabel;
        _categoryCategories = cats;
        _categorySummary = sum;
      });
    } else {
      setState(() {
        _isLoading = false;
        _categoryCategories = const [];
        _categorySummary = const {};
        _errorMessage =
            res['message']?.toString() ?? 'Failed to load Category Report.';
      });
    }
  }

  Future<void> _loadProductWithModifierReport() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _printedAtStamp = _formatNowStamp();
    });

    final queryDate = _formatDateYMD(_pmSelectedDate);
    final res = await ReportService.instance.fetchProductWithModifierReport(
      date: queryDate,
    );
    if (!mounted) return;

    if (res['success'] == true) {
      final rawNormal = res['normal_products'] as List? ?? [];
      final rawCombo = res['combo_products'] as List? ?? [];
      final rawSum = res['summary'];
      setState(() {
        _isLoading = false;
        _pmReportDateLabel = _formatDateDMY(_pmSelectedDate);
        _pmNormalProducts = rawNormal
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _pmComboProducts = rawCombo
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _pmSummary = rawSum is Map
            ? Map<String, dynamic>.from(rawSum)
            : <String, dynamic>{};
      });
    } else {
      setState(() {
        _isLoading = false;
        _pmReportDateLabel = '';
        _pmNormalProducts = const [];
        _pmComboProducts = const [];
        _pmSummary = const {};
        _errorMessage = res['message']?.toString() ??
            'Failed to load Product with Modifier Report.';
      });
    }
  }

  // ══════════════════════════════════════════════════════
  //  OPTION SELECTION
  // ══════════════════════════════════════════════════════

  Future<void> _onSelectOption(_ReportOption option) async {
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
      case _ReportOption.categoryReport:
        await _loadCategoryReport();
      case _ReportOption.hourlyReport:
        await _loadHourlyReport();
      case _ReportOption.productWithModifierReport:
        await _loadProductWithModifierReport();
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
      case _ReportOption.categoryReport:
        await _loadCategoryReport();
      case _ReportOption.hourlyReport:
        await _loadHourlyReport();
      case _ReportOption.productWithModifierReport:
        await _loadProductWithModifierReport();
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
      case _ReportOption.categoryReport:
        return _categoryDate.isNotEmpty;
      case _ReportOption.hourlyReport:
        return _hourlyDate.isNotEmpty;
      case _ReportOption.productWithModifierReport:
        return _pmReportDateLabel.isNotEmpty;
    }
  }

  List<ThermalReceiptLine> _buildPreviewLines() {
    switch (_selectedOption) {
      case _ReportOption.todaysReport:
        if (_todaysSummary == null) return const [];
        return buildShiftZReportLines(
          businessName: _headerInfo.businessName,
          address: _headerInfo.address,
          addrLine1: _headerInfo.addrLine1,
          addrLine2: _headerInfo.addrLine2,
          phoneNumber: _headerInfo.phoneNumber,
          summary: _todaysSummary!,
          paperSize: _headerInfo.paperSize,
          includeDetailedRevenue: true,
          isTodaysReport: true,
        );
      case _ReportOption.productReport:
        if (_productDate.isEmpty) return const [];
        return buildProductReportLines(
          businessName: _headerInfo.businessName,
          address: _headerInfo.address,
          addrLine1: _headerInfo.addrLine1,
          addrLine2: _headerInfo.addrLine2,
          phoneNumber: _headerInfo.phoneNumber,
          targetDate: _productDate,
          categories: _productCategories,
          summary: _productSummary,
          paperSize: _headerInfo.paperSize,
          printedAt: _printedAtStamp,
        );
      case _ReportOption.categoryReport:
        if (_categoryDate.isEmpty) return const [];
        return buildCategoryReportLines(
          businessName: _headerInfo.businessName,
          address: _headerInfo.address,
          addrLine1: _headerInfo.addrLine1,
          addrLine2: _headerInfo.addrLine2,
          phoneNumber: _headerInfo.phoneNumber,
          targetDate: _categoryDate,
          categories: _categoryCategories,
          summary: _categorySummary,
          paperSize: _headerInfo.paperSize,
          printedAt: _printedAtStamp,
        );
      case _ReportOption.hourlyReport:
        if (_hourlyDate.isEmpty) return const [];
        return buildHourlyReportLines(
          businessName: _headerInfo.businessName,
          address: _headerInfo.address,
          addrLine1: _headerInfo.addrLine1,
          addrLine2: _headerInfo.addrLine2,
          phoneNumber: _headerInfo.phoneNumber,
          targetDate: _hourlyDate,
          hours: _hourlyRows,
          summary: _hourlySummary,
          paperSize: _headerInfo.paperSize,
          printedAt: _printedAtStamp,
        );
      case _ReportOption.productWithModifierReport:
        if (_pmReportDateLabel.isEmpty) return const [];
        return buildProductWithModifierReportLines(
          businessName: _headerInfo.businessName,
          address: _headerInfo.address,
          addrLine1: _headerInfo.addrLine1,
          addrLine2: _headerInfo.addrLine2,
          phoneNumber: _headerInfo.phoneNumber,
          targetDate: _pmReportDateLabel,
          normalProducts: _pmNormalProducts,
          comboProducts: _pmComboProducts,
          summary: _pmSummary,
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
    try {
      final res = switch (_selectedOption) {
        _ReportOption.todaysReport =>
          await ReceiptService.printShiftZReportResult(
            summary: _todaysSummary!,
            includeDetailedRevenue: true,
            isTodaysReport: true,
          ),
        _ReportOption.productReport =>
          await ReceiptService.printProductReportResult(
            targetDate: _productDate,
            categories: _productCategories,
            summary: _productSummary,
            printedAt: _printedAtStamp,
          ),
        _ReportOption.categoryReport =>
          await ReceiptService.printCategoryReportResult(
            targetDate: _categoryDate,
            categories: _categoryCategories,
            summary: _categorySummary,
            printedAt: _printedAtStamp,
          ),
        _ReportOption.hourlyReport =>
          await ReceiptService.printHourlyReportResult(
            targetDate: _hourlyDate,
            hours: _hourlyRows,
            summary: _hourlySummary,
            printedAt: _printedAtStamp,
          ),
        _ReportOption.productWithModifierReport =>
          await ReceiptService.printProductWithModifierReportResult(
            targetDate: _pmReportDateLabel,
            normalProducts: _pmNormalProducts,
            comboProducts: _pmComboProducts,
            summary: _pmSummary,
            printedAt: _printedAtStamp,
          ),
      };

      if (!mounted) return;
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
    } finally {
      if (mounted) {
        setState(() => _isPrinting = false);
      }
    }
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
        key: const ValueKey('reports_date_range_selector'),
        onTap: _isLoading ? null : _pickDateRange,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: hasRange ? AppConstants.posGreenLight : AppConstants.posSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: hasRange
                  ? AppConstants.posGreen
                  : AppConstants.posGreenBorder,
              width: hasRange ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.date_range_rounded,
                size: 17,
                color: AppConstants.posGreenDark,
              ),
              const SizedBox(width: 9),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.posTextDark,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 9),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 21,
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
                  'Date: $_dateDisplayLabel  •  Receipt Preview',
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
                      disabledBackgroundColor: _isPrinting
                          ? AppConstants.posGreen.withValues(alpha: 0.85)
                          : const Color(0xFFE5E7EB),
                      disabledForegroundColor: _isPrinting
                          ? Colors.white
                          : const Color(0xFF9CA3AF),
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
      logoBytes: _headerInfo.logoBytes,
    );
  }
}

