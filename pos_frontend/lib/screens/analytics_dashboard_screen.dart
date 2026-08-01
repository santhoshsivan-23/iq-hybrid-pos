import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/analytics_service.dart';

class AnalyticsDashboardScreen extends StatefulWidget {
  const AnalyticsDashboardScreen({super.key});

  @override
  State<AnalyticsDashboardScreen> createState() => _AnalyticsDashboardScreenState();
}

class _AnalyticsDashboardScreenState extends State<AnalyticsDashboardScreen> {
  bool _isLoading = true;

  // Date Range state
  late DateTime _startDate;
  late DateTime _endDate;

  // Raw API response data
  Map<String, dynamic>? _stats;
  List<Map<String, dynamic>> _allDailyData = [];

  // Chart windowing state (7-day window)
  int _windowStartIndex = 0; // index in _allDailyData for start of current 7-day window

  // Tooltip / hover state on chart
  int? _hoveredBarIndex;

  @override
  void initState() {
    super.initState();
    // Default to last 7 days ending today
    final now = DateTime.now();
    _endDate = DateTime(now.year, now.month, now.day);
    _startDate = _endDate.subtract(const Duration(days: 6));

    _loadAnalytics();
  }

  String _formatDateForApi(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _formatDateForDisplay(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day}';
  }

  String _formatCurrency(num value) {
    return '\$${value.toStringAsFixed(2).replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    )}';
  }

  String _formatNumber(num value) {
    return value.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]},',
    );
  }

  Future<void> _loadAnalytics() async {
    setState(() {
      _isLoading = true;
    });

    final sStr = _formatDateForApi(_startDate);
    final eStr = _formatDateForApi(_endDate);

    final res = await AnalyticsService.instance.getAnalytics(
      startDate: sStr,
      endDate: eStr,
    );

    if (!mounted) return;

    if (res['success'] == true) {
      final stats = res['stats'] as Map<String, dynamic>? ?? {};
      final rawDaily = (res['daily_data'] as List<dynamic>? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

      // If database has 0 total orders, automatically offer to seed sample data
      if (stats['total_orders'] == 0 && rawDaily.every((d) => (d['revenue'] as num) == 0)) {
        // Attempt seed data in background so the user gets realistic data
        await AnalyticsService.instance.seedSampleData();
        final reFetch = await AnalyticsService.instance.getAnalytics(
          startDate: sStr,
          endDate: eStr,
        );
        if (reFetch['success'] == true) {
          setState(() {
            _stats = reFetch['stats'] as Map<String, dynamic>? ?? {};
            _allDailyData = (reFetch['daily_data'] as List<dynamic>? ?? [])
                .map((item) => Map<String, dynamic>.from(item as Map))
                .toList();
            _initWindowIndex();
            _isLoading = false;
          });
          return;
        }
      }

      setState(() {
        _stats = stats;
        _allDailyData = rawDaily;
        _initWindowIndex();
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
      });
    }
  }

  /// Initialize the 7-day window start index.
  /// REQUIREMENT: "If the selected date range is greater than 7 days (for example, 10, 15, or 30 days),
  /// initially display the most recent 7-day period within the selected range."
  void _initWindowIndex() {
    if (_allDailyData.length <= 7) {
      _windowStartIndex = 0;
    } else {
      // Point to the last 7 days of the selected date range
      _windowStartIndex = _allDailyData.length - 7;
    }
  }

  /// Navigation: Previous 7 days window
  void _prevWindow() {
    if (_windowStartIndex > 0) {
      setState(() {
        _windowStartIndex = (_windowStartIndex - 7).clamp(0, _allDailyData.length - 1);
      });
    }
  }

  /// Navigation: Next 7 days window
  void _nextWindow() {
    if (_windowStartIndex + 7 < _allDailyData.length) {
      setState(() {
        _windowStartIndex = (_windowStartIndex + 7).clamp(0, _allDailyData.length - 1);
      });
    }
  }

  /// Date Range Picker Popup
  Future<void> _selectDateRange() async {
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

    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
      });
      _loadAnalytics();
    }
  }



  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF8FAFC),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTopHeader(),
              const SizedBox(height: 24),
              _buildSummaryCards(),
              const SizedBox(height: 28),
              // ── 3 Side-by-Side Cards Layout ────────────────────────
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 1050) {
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 2,
                            child: _buildRevenueAnalysisCard(),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 1,
                            child: _buildSalesSummaryCard(),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 1,
                            child: _buildProductCategoryCard(),
                          ),
                        ],
                      ),
                    );
                  } else if (constraints.maxWidth >= 700) {
                    return Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 6,
                              child: _buildRevenueAnalysisCard(),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              flex: 4,
                              child: _buildSalesSummaryCard(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        _buildProductCategoryCard(),
                      ],
                    );
                  } else {
                    return Column(
                      children: [
                        _buildRevenueAnalysisCard(),
                        const SizedBox(height: 20),
                        _buildSalesSummaryCard(),
                        const SizedBox(height: 20),
                        _buildProductCategoryCard(),
                      ],
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // â”€â”€ 1. Top Header â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  Widget _buildTopHeader() {
    final rangeText = '${_formatDateForDisplay(_startDate)} - ${_formatDateForDisplay(_endDate)}';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Analytics Dashboard',
              style: GoogleFonts.inter(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0F172A),
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              "Monitor your restaurant's performance and growth metrics.",
              style: GoogleFonts.inter(
                fontSize: 14,
                color: const Color(0xFF64748B),
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        Row(
          children: [
            // Date Range Display Container
            InkWell(
              onTap: _selectDateRange,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.02),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'RANGE',
                          style: GoogleFonts.inter(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF94A3B8),
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          rangeText,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            // Apply Filter Button
            ElevatedButton(
              onPressed: _loadAnalytics,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'Apply Filter',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // â”€â”€ 2. Summary Cards Row â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  Widget _buildSummaryCards() {
    final totalOrders = _stats?['total_orders'] ?? 0;
    final completed = _stats?['completed_orders'] ?? 0;
    final pending = _stats?['pending_orders'] ?? 0;
    final cancelled = _stats?['cancelled_orders'] ?? 0;

    final completionRate = _stats?['completion_rate'] ?? 0;
    final cancellationRate = _stats?['cancellation_rate'] ?? 0;
    final ordersGrowth = _stats?['orders_growth'] ?? 0.0;

    return Row(
      children: [
        // Card 1: TOTAL ORDERS
        Expanded(
          child: _buildSummaryCard(
            title: 'TOTAL ORDERS',
            value: _formatNumber(totalOrders),
            badgeText: '${ordersGrowth >= 0 ? '+' : ''}${ordersGrowth.toStringAsFixed(1)}%',
            badgeBg: const Color(0xFFD1FAE5),
            badgeTextColor: const Color(0xFF059669),
            icon: Icons.receipt_long_outlined,
            iconBg: const Color(0xFFECFDF5),
            iconColor: const Color(0xFF10B981),
          ),
        ),
        const SizedBox(width: 16),
        // Card 2: COMPLETED
        Expanded(
          child: _buildSummaryCard(
            title: 'COMPLETED',
            value: _formatNumber(completed),
            badgeText: '$completionRate% Rate',
            badgeBg: const Color(0xFFDBEAFE),
            badgeTextColor: const Color(0xFF2563EB),
            icon: Icons.check_circle_outline,
            iconBg: const Color(0xFFEFF6FF),
            iconColor: const Color(0xFF3B82F6),
          ),
        ),
        const SizedBox(width: 16),
        // Card 3: PENDING
        Expanded(
          child: _buildSummaryCard(
            title: 'PENDING',
            value: _formatNumber(pending),
            badgeText: 'Avg 12m',
            badgeBg: const Color(0xFFFEF3C7),
            badgeTextColor: const Color(0xFFD97706),
            icon: Icons.hourglass_empty_rounded,
            iconBg: const Color(0xFFFFFBEB),
            iconColor: const Color(0xFFF59E0B),
          ),
        ),
        const SizedBox(width: 16),
        // Card 4: CANCELLED
        Expanded(
          child: _buildSummaryCard(
            title: 'CANCELLED',
            value: _formatNumber(cancelled),
            badgeText: '$cancellationRate%',
            badgeBg: const Color(0xFFFEE2E2),
            badgeTextColor: const Color(0xFFDC2626),
            icon: Icons.cancel_outlined,
            iconBg: const Color(0xFFFEF2F2),
            iconColor: const Color(0xFFEF4444),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required String value,
    required String badgeText,
    required Color badgeBg,
    required Color badgeTextColor,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (badgeText.contains('+'))
                      const Padding(
                        padding: EdgeInsets.only(right: 2),
                        child: Icon(Icons.trending_up, size: 13, color: Color(0xFF059669)),
                      ),
                    Text(
                      badgeText,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: badgeTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF94A3B8),
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          _isLoading
              ? Container(
                  height: 32,
                  width: 80,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                )
              : Text(
                  value,
                  style: GoogleFonts.inter(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF0F172A),
                    letterSpacing: -0.5,
                  ),
                ),
        ],
      ),
    );
  }

  // â”€â”€ 3. Revenue Analysis Card (Chart) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  Widget _buildRevenueAnalysisCard() {
    final totalRevenue = (_stats?['net_sales'] as num?)?.toDouble() ?? (_stats?['total_revenue'] as num?)?.toDouble() ?? 0.0;
    final revenueGrowth = (_stats?['revenue_growth'] as num?)?.toDouble() ?? 0.0;

    // Slice current 7-day window from _allDailyData
    final visibleWindow = _getVisible7DayWindow();

    final canPrev = _windowStartIndex > 0;
    final canNext = _windowStartIndex + 7 < _allDailyData.length;

    final windowEndIndex = (_windowStartIndex + 7).clamp(0, _allDailyData.length);
    final rangeWindowInfo = _allDailyData.isEmpty
        ? ''
        : 'Day ${_windowStartIndex + 1} - $windowEndIndex of ${_allDailyData.length}';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row with Title & Segment Toggle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.payments_outlined,
                      color: Color(0xFF10B981),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Revenue Analysis',
                    style: GoogleFonts.inter(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              // Weekly Badge (only 'Weekly' option)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Weekly',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          // Sub-Header Metrics: NET SALES REVENUE & 7-Day Window Navigation
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NET SALES REVENUE',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF94A3B8),
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        _formatCurrency(totalRevenue),
                        style: GoogleFonts.inter(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF0F172A),
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD1FAE5),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.trending_up, size: 14, color: Color(0xFF059669)),
                            const SizedBox(width: 2),
                            Text(
                              '${revenueGrowth >= 0 ? '' : ''}${revenueGrowth.toStringAsFixed(1)}%',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF059669),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              // Navigation Buttons (◀ Previous and Next ▶)
              Row(
                children: [
                  // Window Pagination Info & Buttons
                  if (_allDailyData.length > 7) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        rangeWindowInfo,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  // Previous Button â—€
                  IconButton(
                    onPressed: canPrev ? _prevWindow : null,
                    tooltip: 'Previous 7 days',
                    icon: Icon(
                      Icons.arrow_back_ios_rounded,
                      size: 16,
                      color: canPrev ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: canPrev ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
                      padding: const EdgeInsets.all(8),
                      minimumSize: const Size(36, 36),
                    ),
                  ),
                  const SizedBox(width: 4),
                  // Next Button â–¶
                  IconButton(
                    onPressed: canNext ? _nextWindow : null,
                    tooltip: 'Next 7 days',
                    icon: Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 16,
                      color: canNext ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: canNext ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
                      padding: const EdgeInsets.all(8),
                      minimumSize: const Size(36, 36),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 28),
          // Bar Chart rendering 7 days at a time
          _build7DayBarChart(visibleWindow),
        ],
      ),
    );
  }

  /// Get exact 7-day slice from _allDailyData starting at _windowStartIndex
  List<Map<String, dynamic>> _getVisible7DayWindow() {
    if (_allDailyData.isEmpty) {
      // Dummy 7 days fallback for immediate rendering
      const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      return List.generate(
        7,
        (i) => {
          'date': '2026-07-${24 + i}',
          'day': days[i],
          'formatted_date': 'Jul ${24 + i}',
          'revenue': 0.0,
          'total_orders': 0,
        },
      );
    }

    final end = (_windowStartIndex + 7).clamp(0, _allDailyData.length);
    final slice = _allDailyData.sublist(_windowStartIndex, end);

    // If slice has fewer than 7 days (e.g. user selected 3 days), pad to 7 days for uniform layout
    while (slice.length < 7) {
      slice.add({
        'date': '',
        'day': 'â€”',
        'formatted_date': 'â€”',
        'revenue': 0.0,
        'total_orders': 0,
      });
    }

    return slice;
  }

  // â”€â”€ 4. 7-Day Bar Chart Widget â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
  Widget _build7DayBarChart(List<Map<String, dynamic>> windowData) {
    if (_isLoading) {
      return SizedBox(
        height: 260,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: Color(0xFF10B981), strokeWidth: 2.5),
              const SizedBox(height: 12),
              Text(
                'Loading chart data...',
                style: GoogleFonts.inter(color: const Color(0xFF64748B), fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    // Determine max revenue among the 7 visible days for proper height scaling
    double maxRevenue = 0.0;
    for (final d in windowData) {
      final rev = (d['revenue'] as num?)?.toDouble() ?? 0.0;
      if (rev > maxRevenue) maxRevenue = rev;
    }
    if (maxRevenue == 0) maxRevenue = 1000.0; // fallback scaling

    return SizedBox(
      height: 280,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                // Background Horizontal Grid Lines
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(4, (index) {
                    return Divider(
                      color: const Color(0xFFF1F5F9),
                      thickness: 1.2,
                      height: 1,
                    );
                  }),
                ),
                // 7 Bar Columns
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(7, (i) {
                    final dayObj = windowData[i];
                    final rev = (dayObj['revenue'] as num?)?.toDouble() ?? 0.0;
                    final totalOrders = dayObj['total_orders'] ?? 0;
                    final dayAbbr = dayObj['day'] ?? '';
                    final dateLabel = dayObj['formatted_date'] ?? '';

                    final heightFactor = (rev / maxRevenue).clamp(0.05, 1.0);
                    final isHovered = _hoveredBarIndex == i;

                    return Expanded(
                      child: MouseRegion(
                        onEnter: (_) => setState(() => _hoveredBarIndex = i),
                        onExit: (_) => setState(() => _hoveredBarIndex = null),
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _hoveredBarIndex = (_hoveredBarIndex == i) ? null : i;
                            });
                          },
                          child: Stack(
                            alignment: Alignment.bottomCenter,
                            clipBehavior: Clip.none,
                            children: [
                              // Hover Tooltip Popover
                              if (isHovered && rev > 0)
                                Positioned(
                                  bottom: (200 * heightFactor) + 10,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 150),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F172A),
                                      borderRadius: BorderRadius.circular(8),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(0.15),
                                          blurRadius: 8,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          dateLabel,
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w500,
                                            color: const Color(0xFF94A3B8),
                                          ),
                                        ),
                                        Text(
                                          _formatCurrency(rev),
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                        Text(
                                          '$totalOrders orders',
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            color: const Color(0xFF34D399),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              // Bar Container
                              Align(
                                alignment: Alignment.bottomCenter,
                                child: Container(
                                  width: 48,
                                  height: 200 * heightFactor,
                                  decoration: BoxDecoration(
                                    color: isHovered
                                        ? const Color(0xFF059669)
                                        : (rev > 0 ? const Color(0xFF10B981) : const Color(0xFFE2E8F0)),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(8),
                                    ),
                                    boxShadow: isHovered
                                        ? [
                                            BoxShadow(
                                              color: const Color(0xFF10B981).withOpacity(0.3),
                                              blurRadius: 10,
                                              offset: const Offset(0, 4),
                                            ),
                                          ]
                                        : [],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // X-Axis Labels (MON, TUE, WED...)
          Row(
            children: List.generate(7, (i) {
              final dayObj = windowData[i];
              final dayAbbr = dayObj['day'] ?? '';
              final isHovered = _hoveredBarIndex == i;

              return Expanded(
                child: Text(
                  dayAbbr,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: isHovered ? FontWeight.w800 : FontWeight.w700,
                    color: isHovered ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  // ── Product & Category Analysis Card (stub) ──────────────────────
  Widget _buildProductCategoryCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Card header row
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.donut_large_rounded,
                      color: Color(0xFF3B82F6),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Product & Category Analysis',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          'Menu performance & insights',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 18),
              // Indicator 1
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      color: Color(0xFF10B981),
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Product Sales Ranking',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Indicator 2
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.grid_view_rounded,
                      color: Color(0xFF3B82F6),
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Category Revenue Share',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF334155),
                    ),
                  ),
                ],
              ),
            ],
          ),
          // View Analysis button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                // Placeholder button for future detail implementation
              },
              icon: const Icon(Icons.auto_graph_rounded, size: 16, color: Colors.white),
              label: Text(
                'View Analysis',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF3B82F6),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Sales Summary Card ───────────────────────────────────────────
  Widget _buildSalesSummaryCard() {
    final totalSales   = (_stats?['total_sales']    as num?)?.toDouble() ?? 0.0;
    final totalDiscount = (_stats?['total_discount'] as num?)?.toDouble() ?? 0.0;
    final netSales     = (_stats?['net_sales']       as num?)?.toDouble() ?? 0.0;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF1F5F9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Card header
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.bar_chart_rounded,
                      color: Color(0xFF10B981),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sales Summary',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          '${_formatDateForDisplay(_startDate)} - ${_formatDateForDisplay(_endDate)}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 18),
              // Total Sales row
              _buildSalesRow(
                icon: Icons.attach_money_rounded,
                iconBg: const Color(0xFFECFDF5),
                iconColor: const Color(0xFF10B981),
                label: 'Total Sales',
                value: _formatCurrency(totalSales),
                valueColor: const Color(0xFF0F172A),
              ),
              const SizedBox(height: 16),
              // Total Discount row
              _buildSalesRow(
                icon: Icons.local_offer_outlined,
                iconBg: const Color(0xFFFFF7ED),
                iconColor: const Color(0xFFF59E0B),
                label: 'Total Discount',
                value: '- ${_formatCurrency(totalDiscount)}',
                valueColor: const Color(0xFFD97706),
              ),
            ],
          ),
          // Net Sales row (highlighted at bottom)
          Column(
            children: [
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.trending_up_rounded,
                            color: Color(0xFF059669), size: 18),
                        const SizedBox(width: 8),
                        Text(
                          'Net Sales',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF059669),
                          ),
                        ),
                      ],
                    ),
                    _isLoading
                        ? Container(
                            height: 16,
                            width: 60,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD1FAE5),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          )
                        : Text(
                            _formatCurrency(netSales),
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF059669),
                            ),
                          ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSalesRow({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: iconColor, size: 15),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF64748B),
              ),
            ),
          ],
        ),
        _isLoading
            ? Container(
                height: 12,
                width: 50,
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(4),
                ),
              )
            : Text(
                value,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: valueColor,
                ),
              ),
      ],
    );
  }
}

/// Compact, elegant Date Range Picker Popup Modal
class CompactDateRangePickerPopup extends StatefulWidget {
  final DateTime initialStartDate;
  final DateTime initialEndDate;

  const CompactDateRangePickerPopup({
    super.key,
    required this.initialStartDate,
    required this.initialEndDate,
  });

  @override
  State<CompactDateRangePickerPopup> createState() => _CompactDateRangePickerPopupState();
}

class _CompactDateRangePickerPopupState extends State<CompactDateRangePickerPopup> {
  late DateTime _tempStart;
  late DateTime _tempEnd;
  late DateTime _displayedMonth;

  bool _isSelectingStart = true;
  String _activePreset = '';

  @override
  void initState() {
    super.initState();
    _tempStart = DateTime(widget.initialStartDate.year, widget.initialStartDate.month, widget.initialStartDate.day);
    _tempEnd = DateTime(widget.initialEndDate.year, widget.initialEndDate.month, widget.initialEndDate.day);
    _displayedMonth = DateTime(_tempEnd.year, _tempEnd.month, 1);
  }

  void _applyQuickPreset(String presetLabel, int daysBack) {
    final today = DateTime.now();
    final endDate = DateTime(today.year, today.month, today.day);
    final startDate = endDate.subtract(Duration(days: daysBack - 1));

    setState(() {
      _activePreset = presetLabel;
      _tempStart = startDate;
      _tempEnd = endDate;
      _displayedMonth = DateTime(endDate.year, endDate.month, 1);
      _isSelectingStart = true;
    });
  }

  void _applyThisMonth() {
    final today = DateTime.now();
    final startDate = DateTime(today.year, today.month, 1);
    final endDate = DateTime(today.year, today.month, today.day);

    setState(() {
      _activePreset = 'This Month';
      _tempStart = startDate;
      _tempEnd = endDate;
      _displayedMonth = DateTime(endDate.year, endDate.month, 1);
      _isSelectingStart = true;
    });
  }

  void _onDateTapped(DateTime date) {
    setState(() {
      _activePreset = '';
      if (_isSelectingStart || date.isBefore(_tempStart)) {
        _tempStart = date;
        _tempEnd = date;
        _isSelectingStart = false;
      } else {
        _tempEnd = date;
        _isSelectingStart = true;
      }
    });
  }

  void _prevMonth() {
    setState(() {
      _displayedMonth = DateTime(_displayedMonth.year, _displayedMonth.month - 1, 1);
    });
  }

  void _nextMonth() {
    setState(() {
      _displayedMonth = DateTime(_displayedMonth.year, _displayedMonth.month + 1, 1);
    });
  }

  String _formatDateShort(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];

    final monthTitle = '${monthNames[_displayedMonth.month - 1]} ${_displayedMonth.year}';

    // Calendar grid math
    final daysInMonth = DateTime(_displayedMonth.year, _displayedMonth.month + 1, 0).day;
    final firstWeekday = DateTime(_displayedMonth.year, _displayedMonth.month, 1).weekday % 7; // 0 for Sunday

    return Container(
      width: 400,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.date_range_rounded, color: Color(0xFF10B981), size: 18),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Select Date Range',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              IconButton(
                onPressed: () => Navigator.pop(context, null),
                icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF64748B)),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFF1F5F9),
                  padding: const EdgeInsets.all(6),
                  minimumSize: const Size(32, 32),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Quick Preset Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _presetPill('7 Days', () => _applyQuickPreset('7 Days', 7)),
                const SizedBox(width: 8),
                _presetPill('14 Days', () => _applyQuickPreset('14 Days', 14)),
                const SizedBox(width: 8),
                _presetPill('30 Days', () => _applyQuickPreset('30 Days', 30)),
                const SizedBox(width: 8),
                _presetPill('This Month', _applyThisMonth),
              ],
            ),
          ),
          const SizedBox(height: 18),
          // Month Navigator (â—€ July 2026 â–¶)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: _prevMonth,
                icon: const Icon(Icons.chevron_left_rounded, size: 22, color: Color(0xFF0F172A)),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFF1F5F9),
                  padding: const EdgeInsets.all(6),
                  minimumSize: const Size(32, 32),
                ),
              ),
              Text(
                monthTitle,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              IconButton(
                onPressed: _nextMonth,
                icon: const Icon(Icons.chevron_right_rounded, size: 22, color: Color(0xFF0F172A)),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFF1F5F9),
                  padding: const EdgeInsets.all(6),
                  minimumSize: const Size(32, 32),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Days Header (Sun Mon Tue...)
          Row(
            children: ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map((day) {
              return Expanded(
                child: Center(
                  child: Text(
                    day,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          // Calendar Grid
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              childAspectRatio: 1.1,
            ),
            itemCount: firstWeekday + daysInMonth,
            itemBuilder: (context, index) {
              if (index < firstWeekday) {
                return const SizedBox();
              }
              final dayNum = index - firstWeekday + 1;
              final cellDate = DateTime(_displayedMonth.year, _displayedMonth.month, dayNum);

              final isStart = cellDate.year == _tempStart.year &&
                  cellDate.month == _tempStart.month &&
                  cellDate.day == _tempStart.day;

              final isEnd = cellDate.year == _tempEnd.year &&
                  cellDate.month == _tempEnd.month &&
                  cellDate.day == _tempEnd.day;

              final inRange = cellDate.isAfter(_tempStart) && cellDate.isBefore(_tempEnd);

              Color bgColor = Colors.transparent;
              Color textColor = const Color(0xFF1E293B);
              FontWeight fontWeight = FontWeight.w500;

              if (isStart || isEnd) {
                bgColor = const Color(0xFF10B981);
                textColor = Colors.white;
                fontWeight = FontWeight.w700;
              } else if (inRange) {
                bgColor = const Color(0xFFECFDF5);
                textColor = const Color(0xFF059669);
                fontWeight = FontWeight.w600;
              }

              return InkWell(
                onTap: () => _onDateTapped(cellDate),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Text(
                      '$dayNum',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: fontWeight,
                        color: textColor,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 14),
          // Selection Summary & Actions
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SELECTED RANGE',
                    style: GoogleFonts.inter(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF94A3B8),
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_formatDateShort(_tempStart)} - ${_formatDateShort(_tempEnd)}',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, null),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF64748B),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.pop(
                        context,
                        DateTimeRange(start: _tempStart, end: _tempEnd),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Apply',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _presetPill(String label, VoidCallback onTap) {
    final isSelected = _activePreset == label;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF10B981) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }
}
