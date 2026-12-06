import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/sales_commission_service.dart';
import '../utils/currency.dart';
import '../utils/sales_commission_helpers.dart';
import '../widgets/sales_commission_chart.dart';
import '../widgets/sales_commission_shared.dart';
import 'staff_commission_details_screen.dart';

/// Top-level Sales Commission overview dashboard listing all staff commission
/// earnings, summary KPIs, comparative chart, and navigation to staff details.
class SalesCommissionScreen extends StatefulWidget {
  const SalesCommissionScreen({super.key});

  @override
  State<SalesCommissionScreen> createState() => _SalesCommissionScreenState();
}

class _SalesCommissionScreenState extends State<SalesCommissionScreen> {
  final TextEditingController _searchController = TextEditingController();

  CommissionDateFilter _pendingFilter = CommissionDateFilter.today;
  CommissionDateFilter _activeFilter = CommissionDateFilter.today;
  DateTimeRange? _pendingCustomRange;
  DateTimeRange? _activeCustomRange;

  String _searchQuery = '';
  bool _isLoading = true;
  String? _errorMessage;
  double _totalCommissionAmount = 0.0;
  List<StaffCommissionSummary> _staffSummaries = <StaffCommissionSummary>[];

  @override
  void initState() {
    super.initState();
    _loadStaffSummary();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadStaffSummary() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final range = dateRangeForCommissionFilter(
      _activeFilter,
      customRange: _activeCustomRange,
    );

    try {
      final result = await SalesCommissionService.instance.fetchStaffSummary(
        startDate: range.startDate,
        endDate: range.endDate,
      );
      if (!mounted) return;
      setState(() {
        _totalCommissionAmount = result.totalCommissionAmount;
        _staffSummaries = result.staff;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _handleFilterSelected(CommissionDateFilter next) async {
    if (next == CommissionDateFilter.custom) {
      final picked = await showCommissionDateRangeDialog(
        context,
        currentRange: _pendingCustomRange ?? _activeCustomRange,
      );
      if (!mounted) return;
      if (picked != null) {
        setState(() {
          _pendingFilter = CommissionDateFilter.custom;
          _pendingCustomRange = picked;
        });
      }
      return;
    }

    setState(() {
      _pendingFilter = next;
    });
  }

  void _applySelectedFilter() {
    setState(() {
      _activeFilter = _pendingFilter;
      _activeCustomRange = _pendingCustomRange;
    });
    _loadStaffSummary();
  }

  List<StaffCommissionSummary> get _filteredStaff {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _staffSummaries;
    return _staffSummaries
        .where(
          (s) =>
              s.username.toLowerCase().contains(q) ||
              s.role.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  Future<void> _openStaffDetails(StaffCommissionSummary staff) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => StaffCommissionDetailsScreen(
          staff: staff,
          initialFilter: _activeFilter,
          initialCustomRange: _activeCustomRange,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredStaff;
    final hasSearch = _searchQuery.trim().isNotEmpty;
    final totalOrders = filtered.fold<int>(0, (sum, s) => sum + s.orderCount);
    final displayedTotalCommission = hasSearch
        ? filtered.fold<double>(0.0, (sum, s) => sum + s.totalCommissionAmount)
        : _totalCommissionAmount;

    return Container(
      color: SalesCommissionColors.pageBg,
      width: double.infinity,
      height: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 900;
          final horizontalPadding = constraints.maxWidth >= 640 ? 20.0 : 12.0;

          return SingleChildScrollView(
            padding: EdgeInsets.all(horizontalPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(constraints.maxWidth),
                const SizedBox(height: 24),
                _buildFiltersBar(constraints.maxWidth),
                const SizedBox(height: 20),
                if (_errorMessage != null) ...[
                  SalesCommissionErrorBanner(
                    message: _errorMessage!,
                    onRetry: _loadStaffSummary,
                  ),
                  const SizedBox(height: 16),
                ],
                _buildOverviewSection(
                  isWide: isWide,
                  filteredStaff: filtered,
                  displayedTotalCommission: displayedTotalCommission,
                  totalOrders: totalOrders,
                ),
                const SizedBox(height: 20),
                _buildStaffTableCard(filtered),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(double maxWidth) {
    final compact = maxWidth < 640;
    final titleSection = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 58 : 76,
          height: compact ? 58 : 76,
          decoration: BoxDecoration(
            color: SalesCommissionColors.greenSoftBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: SalesCommissionColors.greenPrimary,
              width: 2,
            ),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.badge_outlined,
            size: compact ? 30 : 38,
            color: SalesCommissionColors.greenPrimary,
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sales Commission',
                style: TextStyle(
                  fontSize: compact ? 24 : 30,
                  fontWeight: FontWeight.w700,
                  color: SalesCommissionColors.textPrimary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Track staff commission performance and review individual order earnings',
                style: TextStyle(
                  fontSize: 14,
                  color: SalesCommissionColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final refreshButton = SalesCommissionSecondaryButton(
      label: 'Refresh',
      icon: Icons.refresh_rounded,
      onPressed: _isLoading ? null : _loadStaffSummary,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      borderRadius: 12,
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleSection,
          const SizedBox(height: 12),
          refreshButton,
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleSection),
        const SizedBox(width: 20),
        refreshButton,
      ],
    );
  }

  Widget _buildFiltersBar(double maxWidth) {
    final searchWidth = math.min(320.0, math.max(220.0, maxWidth - 32));
    final dropdownWidth = math.min(265.0, math.max(190.0, maxWidth - 32));

    final searchBox = SizedBox(
      width: searchWidth,
      height: 48,
      child: TextField(
        controller: _searchController,
        onChanged: (value) => setState(() => _searchQuery = value),
        style: const TextStyle(
          fontSize: 14,
          color: SalesCommissionColors.textPrimary,
        ),
        decoration: InputDecoration(
          hintText: 'Search staff by name or role...',
          hintStyle: const TextStyle(
            fontSize: 13.5,
            color: SalesCommissionColors.textMuted,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 20,
            color: SalesCommissionColors.textMuted,
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          filled: true,
          fillColor: SalesCommissionColors.pageBg,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: SalesCommissionColors.borderCool,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: SalesCommissionColors.greenPrimary,
              width: 1.5,
            ),
          ),
        ),
      ),
    );

    final filterControls = SalesCommissionFilterControls(
      selectedFilter: _pendingFilter,
      customRange: _pendingCustomRange ?? _activeCustomRange,
      onFilterSelected: _handleFilterSelected,
      onApply: _applySelectedFilter,
      onRefresh: _loadStaffSummary,
      isLoading: _isLoading,
      dropdownWidth: dropdownWidth,
      showRefreshButton: false,
    );

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: [
        filterControls,
        searchBox,
      ],
    );
  }

  Widget _buildOverviewSection({
    required bool isWide,
    required List<StaffCommissionSummary> filteredStaff,
    required double displayedTotalCommission,
    required int totalOrders,
  }) {
    final summaryCards = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _GroupSummaryCard(
          icon: Icons.payments_outlined,
          label: 'Total Commission Earned',
          value: formatCurrency(displayedTotalCommission),
        ),
        const SizedBox(height: 12),
        _GroupSummaryCard(
          icon: Icons.groups_outlined,
          label: 'Staff Members',
          value: '${filteredStaff.length}',
        ),
        const SizedBox(height: 12),
        _GroupSummaryCard(
          icon: Icons.receipt_long_outlined,
          label: 'Commission Orders',
          value: '$totalOrders',
        ),
      ],
    );

    final chartCard = _buildChartCard(filteredStaff);

    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          summaryCards,
          const SizedBox(height: 16),
          chartCard,
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 360, child: summaryCards),
        const SizedBox(width: 16),
        Expanded(child: chartCard),
      ],
    );
  }

  Widget _buildChartCard(List<StaffCommissionSummary> filteredStaff) {
    final sorted = List<StaffCommissionSummary>.from(filteredStaff)
      ..sort(
        (a, b) => b.totalCommissionAmount.compareTo(a.totalCommissionAmount),
      );
    final topStaff = sorted.take(8).toList(growable: false);
    final points = topStaff
        .map(
          (s) => CommissionChartPoint(
            label: s.username,
            amount: s.totalCommissionAmount,
            percentage: s.salesCommissionPercentage ?? 0.0,
            secondaryHint: '${s.orderCount} orders',
          ),
        )
        .toList(growable: false);

    final periodLabel = formatCommissionFilterShortLabel(
      _activeFilter,
      customRange: _activeCustomRange,
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: SalesCommissionColors.pageBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SalesCommissionColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Staff Commission Overview ($periodLabel)',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: SalesCommissionColors.textPrimary,
                ),
              ),
              const SalesCommissionChartLegend(
                primaryLabel: 'Commission Amount',
                secondaryLabel: 'Commission %',
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 280,
            child: _isLoading && _staffSummaries.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(
                      color: SalesCommissionColors.greenPrimary,
                    ),
                  )
                : SalesCommissionComboChart(
                    points: points,
                    height: 280,
                    emptyMessage:
                        'No staff commission data for $periodLabel',
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffTableCard(List<StaffCommissionSummary> staffList) {
    return Container(
      decoration: BoxDecoration(
        color: SalesCommissionColors.pageBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SalesCommissionColors.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isLoading && _staffSummaries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 56),
                child: Center(
                  child: CircularProgressIndicator(
                    color: SalesCommissionColors.greenPrimary,
                  ),
                ),
              )
            else if (staffList.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 48,
                  horizontal: 24,
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.people_outline_rounded,
                      size: 46,
                      color: SalesCommissionColors.textMuted
                          .withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _searchQuery.trim().isNotEmpty
                          ? 'No staff members matched "$_searchQuery".'
                          : 'No sales commission records found for this date range.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: SalesCommissionColors.textMuted,
                      ),
                    ),
                  ],
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: math.max(constraints.maxWidth, 920),
                      ),
                      child: SizedBox(
                        width: math.max(constraints.maxWidth, 920),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTableHeader(),
                            for (var i = 0; i < staffList.length; i++)
                              _buildStaffRow(
                                staffList[i],
                                isLast: i == staffList.length - 1,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTableHeader() {
    return Container(
      color: SalesCommissionColors.greenSoftBg,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
      child: const Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              'Staff Member',
              style: _kTableHeaderStyle,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'Role',
              style: _kTableHeaderStyle,
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              'Orders',
              style: _kTableHeaderStyle,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'Rule Breakdown',
              style: _kTableHeaderStyle,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'Commission Earned',
              style: _kTableHeaderStyle,
            ),
          ),
          SizedBox(
            width: 155,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Action',
                style: _kTableHeaderStyle,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStaffRow(StaffCommissionSummary staff, {required bool isLast}) {
    final initial = staff.username.trim().isNotEmpty
        ? staff.username.trim()[0].toUpperCase()
        : '?';
    final rateLabel = staff.salesCommissionPercentage != null
        ? 'Rate: ${staff.salesCommissionPercentage!.toStringAsFixed(2)}%'
        : 'Rule-based';

    return Container(
      decoration: BoxDecoration(
        color: SalesCommissionColors.pageBg,
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: SalesCommissionColors.rowDivider),
              ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: const BoxDecoration(
                    color: SalesCommissionColors.greenAvatarBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initial,
                    style: const TextStyle(
                      color: SalesCommissionColors.greenValue,
                      fontSize: 23,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        staff.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: SalesCommissionColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$rateLabel • ${staff.status}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: SalesCommissionColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: SalesCommissionRoleBadge(role: staff.role),
            ),
          ),
          Expanded(
            flex: 1,
            child: Text(
              '${staff.orderCount}',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: SalesCommissionColors.textPrimary,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Product: ${formatCurrency(staff.productBasedCommissionEarned)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: SalesCommissionColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Fixed: ${formatCurrency(staff.fixedAmountCommissionEarned)} • %: ${formatCurrency(staff.percentageBasedCommissionEarned)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: SalesCommissionColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              formatCurrency(staff.totalCommissionAmount),
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                color: SalesCommissionColors.greenValue,
              ),
            ),
          ),
          SizedBox(
            width: 155,
            child: Align(
              alignment: Alignment.centerRight,
              child: SalesCommissionSecondaryButton(
                label: 'View Details',
                icon: Icons.visibility_outlined,
                onPressed: () => _openStaffDetails(staff),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const TextStyle _kTableHeaderStyle = TextStyle(
  fontSize: 15,
  fontWeight: FontWeight.w700,
  color: SalesCommissionColors.textPrimary,
);

class _GroupSummaryCard extends StatelessWidget {
  const _GroupSummaryCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: SalesCommissionColors.pageBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SalesCommissionColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: const BoxDecoration(
              color: SalesCommissionColors.greenSoftBg,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: 32,
              color: SalesCommissionColors.greenPrimary,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: SalesCommissionColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: SalesCommissionColors.greenValue,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
