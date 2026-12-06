import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/sales_commission_service.dart';
import '../utils/currency.dart';
import '../utils/sales_commission_helpers.dart';
import '../widgets/sales_commission_chart.dart';
import '../widgets/sales_commission_shared.dart';

/// Individual staff member Sales Commission Details screen matching the
/// per-user breakdown design (summary KPIs, grouped staff orders, selectable
/// order commission details, Last 7 Days combo chart, and order-type split).
class StaffCommissionDetailsScreen extends StatefulWidget {
  const StaffCommissionDetailsScreen({
    super.key,
    required this.staff,
    this.initialFilter = CommissionDateFilter.today,
    this.initialCustomRange,
  });

  final StaffCommissionSummary staff;
  final CommissionDateFilter initialFilter;
  final DateTimeRange? initialCustomRange;

  @override
  State<StaffCommissionDetailsScreen> createState() =>
      _StaffCommissionDetailsScreenState();
}

class _StaffCommissionDetailsScreenState
    extends State<StaffCommissionDetailsScreen> {
  late CommissionDateFilter _pendingFilter;
  late CommissionDateFilter _activeFilter;
  DateTimeRange? _pendingCustomRange;
  DateTimeRange? _activeCustomRange;

  bool _isLoading = true;
  String? _errorMessage;
  int _loadGeneration = 0;

  StaffCommissionDetailsResult? _details;
  List<StaffOrderCommissionGroup> _groupedOrders =
      <StaffOrderCommissionGroup>[];
  StaffOrderCommissionGroup? _selectedOrder;
  List<CommissionChartPoint> _last7DaysPoints = <CommissionChartPoint>[];

  @override
  void initState() {
    super.initState();
    _pendingFilter = widget.initialFilter;
    _activeFilter = widget.initialFilter;
    _pendingCustomRange = widget.initialCustomRange;
    _activeCustomRange = widget.initialCustomRange;
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final now = DateTime.now();
    final range = dateRangeForCommissionFilter(
      _activeFilter,
      now: now,
      customRange: _activeCustomRange,
    );
    final chartEnd = range.endDate ??
        DateTime(now.year, now.month, now.day, 23, 59, 59);
    final chartStart = DateTime(chartEnd.year, chartEnd.month, chartEnd.day)
        .subtract(const Duration(days: 6));

    final covers7DaysAlready = range.startDate == null ||
        !range.startDate!.isAfter(chartStart);

    try {
      final detailsFuture = SalesCommissionService.instance.fetchStaffDetails(
        widget.staff.userId,
        startDate: range.startDate,
        endDate: range.endDate,
      );

      final Future<StaffCommissionDetailsResult?> sevenDayFuture =
          covers7DaysAlready
              ? Future<StaffCommissionDetailsResult?>.value(null)
              : SalesCommissionService.instance
                  .fetchStaffDetails(
                    widget.staff.userId,
                    startDate: chartStart,
                    endDate: chartEnd,
                  )
                  .then<StaffCommissionDetailsResult?>((v) => v)
                  .catchError((_) => null);

      final details = await detailsFuture;
      final sevenDayDetails = await sevenDayFuture;

      if (!mounted || generation != _loadGeneration) return;

      final grouped = groupCommissionEntriesByOrder(details.entries);
      final chartSourceEntries = sevenDayDetails?.entries ?? details.entries;
      final points = buildLast7DaysCommissionPoints(
        chartSourceEntries,
        endDate: chartEnd,
      );

      StaffOrderCommissionGroup? nextSelected;
      if (grouped.isNotEmpty) {
        final previousId = _selectedOrder?.orderId;
        if (previousId != null) {
          for (final order in grouped) {
            if (order.orderId == previousId) {
              nextSelected = order;
              break;
            }
          }
        }
        nextSelected ??= grouped.first;
      }

      setState(() {
        _details = details;
        _groupedOrders = grouped;
        _selectedOrder = nextSelected;
        _last7DaysPoints = points;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _handleFilterSelected(CommissionDateFilter next) async {
    if (next == CommissionDateFilter.custom) {
      await _pickCustomRangeAndMaybeApply(applyImmediately: false);
      return;
    }

    setState(() {
      _pendingFilter = next;
    });
  }

  Future<void> _pickCustomRangeAndMaybeApply({
    required bool applyImmediately,
  }) async {
    final picked = await showCommissionDateRangeDialog(
      context,
      currentRange: _pendingCustomRange ?? _activeCustomRange,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _pendingFilter = CommissionDateFilter.custom;
      _pendingCustomRange = picked;
      if (applyImmediately) {
        _activeFilter = CommissionDateFilter.custom;
        _activeCustomRange = picked;
      }
    });
    if (applyImmediately) {
      _loadDetails();
    }
  }

  void _applyFilter() {
    setState(() {
      _activeFilter = _pendingFilter;
      _activeCustomRange = _pendingCustomRange;
    });
    _loadDetails();
  }

  @override
  Widget build(BuildContext context) {
    final staff = _details?.staff ?? widget.staff;
    final productEarned =
        _details?.productBasedCommissionEarned ??
            widget.staff.productBasedCommissionEarned;
    final fixedEarned =
        _details?.fixedAmountCommissionEarned ??
            widget.staff.fixedAmountCommissionEarned;
    final percentageEarned =
        _details?.percentageBasedCommissionEarned ??
            widget.staff.percentageBasedCommissionEarned;
    final totalEarned =
        _details?.totalCommissionEarned ?? widget.staff.totalCommissionAmount;

    final breakdown = computeOrderTypeBreakdown(
      _details?.entries ?? const <CommissionLedgerEntry>[],
      authoritativeTotal: _details?.totalCommissionEarned ?? totalEarned,
    );

    final periodLabel = formatCommissionFilterShortLabel(
      _activeFilter,
      customRange: _activeCustomRange,
    );

    return Scaffold(
      backgroundColor: SalesCommissionColors.pageBg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad = constraints.maxWidth >= 780 ? 32.0 : 14.0;
            final verticalPad = constraints.maxWidth >= 780 ? 24.0 : 14.0;
            final containerPadH = constraints.maxWidth >= 640 ? 22.0 : 14.0;

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPad,
                vertical: verticalPad,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildPageHeader(constraints.maxWidth),
                  const SizedBox(height: 12),
                  if (_errorMessage != null) ...[
                    SalesCommissionErrorBanner(
                      message: _errorMessage!,
                      onRetry: _loadDetails,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      containerPadH,
                      14,
                      containerPadH,
                      20,
                    ),
                    decoration: BoxDecoration(
                      color: SalesCommissionColors.pageBg,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: SalesCommissionColors.borderCool,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x0D0F172A),
                          blurRadius: 14,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildStaffHeader(staff, constraints.maxWidth),
                        const SizedBox(height: 16),
                        _buildSummaryGrid(
                          maxWidth: constraints.maxWidth,
                          productEarned: productEarned,
                          fixedEarned: fixedEarned,
                          percentageEarned: percentageEarned,
                          totalEarned: totalEarned,
                        ),
                        const SizedBox(height: 18),
                        _buildOrdersSectionCard(
                          staffName: staff.username,
                          periodLabel: periodLabel,
                          totalEarned: totalEarned,
                        ),
                        if (_selectedOrder != null) ...[
                          const SizedBox(height: 14),
                          _buildOrderDetailsCard(_selectedOrder!),
                        ],
                        const SizedBox(height: 14),
                        _buildBottomGrid(
                          maxWidth: constraints.maxWidth,
                          periodLabel: periodLabel,
                          breakdown: breakdown,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPageHeader(double maxWidth) {
    final compact = maxWidth < 1050;
    final dropdownWidth = math.min(275.0, math.max(195.0, maxWidth - 36));

    final titleSection = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Back to Sales Commission',
          onPressed: () => Navigator.of(context).maybePop(),
          style: IconButton.styleFrom(
            backgroundColor: SalesCommissionColors.greenButtonBg,
            foregroundColor: SalesCommissionColors.greenDarkText,
            side: const BorderSide(color: SalesCommissionColors.greenBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            minimumSize: const Size(46, 46),
          ),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 12),
        Container(
          width: compact ? 58 : 76,
          height: compact ? 58 : 76,
          decoration: const BoxDecoration(
            color: SalesCommissionColors.greenCircleBg,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.badge_outlined,
            size: compact ? 30 : 38,
            color: SalesCommissionColors.greenPrimary,
          ),
        ),
        const SizedBox(width: 20),
        Flexible(
          child: Text(
            'Sales Commission',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 26 : 36,
              fontWeight: FontWeight.w800,
              color: SalesCommissionColors.textNavy,
              height: 1.15,
            ),
          ),
        ),
      ],
    );

    final actionControls = SalesCommissionFilterControls(
      selectedFilter: _pendingFilter,
      customRange: _pendingCustomRange ?? _activeCustomRange,
      onFilterSelected: _handleFilterSelected,
      onApply: _applyFilter,
      onRefresh: _loadDetails,
      isLoading: _isLoading,
      dropdownWidth: dropdownWidth,
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleSection,
          const SizedBox(height: 14),
          actionControls,
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: titleSection),
        const SizedBox(width: 16),
        actionControls,
      ],
    );
  }

  Widget _buildStaffHeader(StaffCommissionSummary staff, double maxWidth) {
    final compact = maxWidth < 680;
    final bannerDateText = formatCommissionBannerDateLabel(
      _activeFilter,
      customRange: _activeCustomRange,
    );

    final profileBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 64 : 82,
          height: compact ? 64 : 82,
          decoration: const BoxDecoration(
            color: SalesCommissionColors.greenMintBorder,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.person_outline_rounded,
            size: compact ? 32 : 38,
            color: SalesCommissionColors.greenPrimary,
          ),
        ),
        SizedBox(width: compact ? 16 : 25),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                staff.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 23 : 29,
                  fontWeight: FontWeight.w700,
                  color: SalesCommissionColors.textNavy,
                ),
              ),
              const SizedBox(height: 5),
              SalesCommissionRoleBadge(
                role: staff.role,
                showBorder: true,
                fontSize: compact ? 14 : 16,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 6,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final dateButton = InkWell(
      onTap: () => _pickCustomRangeAndMaybeApply(applyImmediately: true),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.calendar_today_outlined,
              size: 17,
              color: SalesCommissionColors.textPrimary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                bannerDateText,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: SalesCommissionColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: SalesCommissionColors.textPrimary,
            ),
          ],
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: SalesCommissionColors.greenMintBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SalesCommissionColors.greenMintBorder),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                profileBlock,
                const SizedBox(height: 10),
                dateButton,
              ],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: profileBlock),
                const SizedBox(width: 16),
                dateButton,
              ],
            ),
    );
  }

  Widget _buildSummaryGrid({
    required double maxWidth,
    required double productEarned,
    required double fixedEarned,
    required double percentageEarned,
    required double totalEarned,
  }) {
    final cards = [
      _DetailKpiCard(
        label: 'Product-based Commission Earned',
        value: formatCurrency(productEarned),
        backgroundColor: SalesCommissionColors.blueBg,
        borderColor: SalesCommissionColors.blueBorder,
        textColor: SalesCommissionColors.blueText,
      ),
      _DetailKpiCard(
        label: 'Fixed Amount Commission Earned',
        value: formatCurrency(fixedEarned),
        backgroundColor: SalesCommissionColors.orangeBg,
        borderColor: SalesCommissionColors.orangeBorder,
        textColor: SalesCommissionColors.orangeText,
      ),
      _DetailKpiCard(
        label: 'Percentage-based Commission Earned',
        value: formatCurrency(percentageEarned),
        backgroundColor: SalesCommissionColors.purpleBg,
        borderColor: SalesCommissionColors.purpleBorder,
        textColor: SalesCommissionColors.purpleText,
      ),
      _DetailKpiCard(
        label: 'Total Commission Earned',
        value: formatCurrency(totalEarned),
        backgroundColor: SalesCommissionColors.greenMintBg,
        borderColor: SalesCommissionColors.greenCardBorder,
        textColor: SalesCommissionColors.greenDarkText,
      ),
    ];

    if (maxWidth >= 980) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              Expanded(child: cards[i]),
              if (i != cards.length - 1) const SizedBox(width: 14),
            ],
          ],
        ),
      );
    }

    if (maxWidth >= 560) {
      return Column(
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 14),
                Expanded(child: cards[1]),
              ],
            ),
          ),
          const SizedBox(height: 14),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[2]),
                const SizedBox(width: 14),
                Expanded(child: cards[3]),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          SizedBox(width: double.infinity, child: cards[i]),
          if (i != cards.length - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildOrdersSectionCard({
    required String staffName,
    required String periodLabel,
    required double totalEarned,
  }) {
    return _SectionCard(
      icon: Icons.list_alt_rounded,
      title: 'Orders for $staffName ($periodLabel)',
      child: _isLoading && _details == null
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 42),
              child: Center(
                child: CircularProgressIndicator(
                  color: SalesCommissionColors.greenPrimary,
                ),
              ),
            )
          : _groupedOrders.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32, horizontal: 20),
                  child: Center(
                    child: Text(
                      'No commissioned orders found for this period.',
                      style: TextStyle(
                        fontSize: 15,
                        color: SalesCommissionColors.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final tableWidth = math.max(constraints.maxWidth, 680.0);
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: tableWidth,
                        child: Column(
                          children: [
                            Table(
                              columnWidths: const {
                                0: FlexColumnWidth(1.2),
                                1: FlexColumnWidth(1.2),
                                2: FlexColumnWidth(1.3),
                                3: FlexColumnWidth(1.4),
                                4: FlexColumnWidth(1.2),
                              },
                              border: const TableBorder(
                                horizontalInside: BorderSide(
                                  color: SalesCommissionColors.cellBorder,
                                ),
                                verticalInside: BorderSide(
                                  color: SalesCommissionColors.cellBorder,
                                ),
                              ),
                              defaultVerticalAlignment:
                                  TableCellVerticalAlignment.middle,
                              children: [
                                TableRow(
                                  decoration: const BoxDecoration(
                                    color: SalesCommissionColors.greenSoftBg,
                                  ),
                                  children: [
                                    _headerCell('Order No'),
                                    _headerCell('Order Type'),
                                    _headerCell('Product Value'),
                                    _headerCell('Commission Amount'),
                                    _headerCell('Action'),
                                  ],
                                ),
                                for (final order in _groupedOrders)
                                  TableRow(
                                    decoration: BoxDecoration(
                                      color: _selectedOrder?.orderId ==
                                              order.orderId
                                          ? SalesCommissionColors.greenButtonBg
                                          : SalesCommissionColors.pageBg,
                                    ),
                                    children: [
                                      _bodyCell(order.displayOrderNumber),
                                      _bodyCell(order.orderTypeLabel),
                                      _bodyCell(
                                        formatCurrency(order.productValue),
                                      ),
                                      _bodyCell(
                                        formatCurrency(order.commissionAmount),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        child: Center(
                                          child:
                                              SalesCommissionSecondaryButton(
                                            label: 'View',
                                            icon: Icons.adjust_rounded,
                                            borderColor:
                                                SalesCommissionColors.greenBar,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 18,
                                              vertical: 8,
                                            ),
                                            borderRadius: 12,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            onPressed: () {
                                              setState(() {
                                                _selectedOrder = order;
                                              });
                                            },
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            Container(
                              decoration: const BoxDecoration(
                                color: SalesCommissionColors.greenSoftBg,
                                border: Border(
                                  top: BorderSide(
                                    color:
                                        SalesCommissionColors.greenMintBorder,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Expanded(
                                    flex: 37,
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 12,
                                      ),
                                      child: Text(
                                        'Total Commission',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: SalesCommissionColors.textNavy,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 14,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 12,
                                      ),
                                      child: Text(
                                        formatCurrency(totalEarned),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          color: SalesCommissionColors
                                              .greenDarkText,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const Expanded(
                                    flex: 12,
                                    child: SizedBox.shrink(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }

  Widget _headerCell(String label) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: SalesCommissionColors.greenMintBorder),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: SalesCommissionColors.textNavy,
        ),
      ),
    );
  }

  Widget _bodyCell(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 16,
          color: SalesCommissionColors.textPrimary,
        ),
      ),
    );
  }

  Widget _buildOrderDetailsCard(StaffOrderCommissionGroup order) {
    return _SectionCard(
      icon: Icons.receipt_long_rounded,
      title: 'Order ${order.displayOrderNumber} – Commission Details',
      trailing: IconButton(
        tooltip: 'Close order details',
        onPressed: () => setState(() => _selectedOrder = null),
        icon: const Icon(
          Icons.close_rounded,
          size: 24,
          color: SalesCommissionColors.textPrimary,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: SalesCommissionColors.greenMintBg,
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _OrderOverviewItem(
                      label: 'Order Type',
                      value: order.orderTypeLabel,
                    ),
                  ),
                  const VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: SalesCommissionColors.greenMintBorder,
                  ),
                  Expanded(
                    child: _OrderOverviewItem(
                      label: 'Product Value',
                      value: formatCurrency(order.productValue),
                    ),
                  ),
                  const VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: SalesCommissionColors.greenMintBorder,
                  ),
                  Expanded(
                    child: _OrderOverviewItem(
                      label: 'Commission Amount',
                      value: formatCurrency(order.commissionAmount),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (order.entries.isNotEmpty) ...[
            const Divider(
              height: 1,
              color: SalesCommissionColors.greenMintBorder,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Commission Breakdown',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: SalesCommissionColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < order.entries.length; i++) ...[
                    _RuleBreakdownRow(entry: order.entries[i]),
                    if (i != order.entries.length - 1)
                      const Divider(
                        height: 10,
                        color: SalesCommissionColors.cellBorder,
                      ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomGrid({
    required double maxWidth,
    required String periodLabel,
    required OrderTypeCommissionBreakdown breakdown,
  }) {
    final chartCard = _buildLast7DaysChartCard();
    final orderTypeCard = _buildOrderTypeCard(
      periodLabel: periodLabel,
      breakdown: breakdown,
    );

    if (maxWidth >= 960) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 18, child: chartCard),
          const SizedBox(width: 18),
          Expanded(flex: 10, child: orderTypeCard),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chartCard,
        const SizedBox(height: 18),
        orderTypeCard,
      ],
    );
  }

  Widget _buildLast7DaysChartCard() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: SalesCommissionColors.pageBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SalesCommissionColors.borderCool),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bar_chart_rounded,
                    size: 27,
                    color: SalesCommissionColors.greenPrimary,
                  ),
                  SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      'Commission Overview (Last 7 Days)',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: SalesCommissionColors.textNavy,
                      ),
                    ),
                  ),
                ],
              ),
              SalesCommissionChartLegend(
                primaryLabel: 'Commission Amount',
                secondaryLabel: 'Commission %',
              ),
            ],
          ),
          const SizedBox(height: 15),
          SizedBox(
            height: 195,
            child: SalesCommissionComboChart(
              points: _last7DaysPoints,
              height: 195,
              emptyMessage: 'No commission activity in the last 7 days',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderTypeCard({
    required String periodLabel,
    required OrderTypeCommissionBreakdown breakdown,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: SalesCommissionColors.pageBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SalesCommissionColors.borderCool),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: SalesCommissionColors.cellBorder),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.donut_large_rounded,
                    size: 29,
                    color: SalesCommissionColors.greenPrimary,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      'Orders by Order Type ($periodLabel)',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: SalesCommissionColors.textNavy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _OrderTypeRow(
              icon: Icons.ramen_dining_outlined,
              label: 'Dine-In',
              amount: breakdown.dineInAmount,
            ),
            _OrderTypeRow(
              icon: Icons.point_of_sale_outlined,
              label: 'Quick Sale',
              amount: breakdown.quickSaleAmount,
            ),
            for (final extra in breakdown.otherTypes)
              _OrderTypeRow(
                icon: Icons.shopping_bag_outlined,
                label: extra.label,
                amount: extra.amount,
              ),
            Container(
              color: SalesCommissionColors.greenSoftBg,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 17),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Total Commission',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: SalesCommissionColors.textNavy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        formatCurrency(breakdown.totalAmount),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: SalesCommissionColors.greenDarkText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailKpiCard extends StatelessWidget {
  const _DetailKpiCard({
    required this.label,
    required this.value,
    required this.backgroundColor,
    required this.borderColor,
    required this.textColor,
  });

  final String label;
  final String value;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 98),
      padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 17),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
          const SizedBox(height: 9),
          Text(
            value,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: SalesCommissionColors.pageBg,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: SalesCommissionColors.borderCool),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
              decoration: const BoxDecoration(
                color: SalesCommissionColors.pageBg,
                border: Border(
                  bottom: BorderSide(
                    color: SalesCommissionColors.greenMintBorder,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: SalesCommissionColors.greenPrimary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 19, color: Colors.white),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: SalesCommissionColors.textNavy,
                      ),
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _OrderOverviewItem extends StatelessWidget {
  const _OrderOverviewItem({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(13),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              color: SalesCommissionColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: SalesCommissionColors.greenDeepText,
            ),
          ),
        ],
      ),
    );
  }
}

class _RuleBreakdownRow extends StatelessWidget {
  const _RuleBreakdownRow({required this.entry});

  final CommissionLedgerEntry entry;

  @override
  Widget build(BuildContext context) {
    final targetName = (entry.productName?.trim().isNotEmpty ?? false)
        ? entry.productName!.trim()
        : (entry.categoryName?.trim().isNotEmpty ?? false)
            ? entry.categoryName!.trim()
            : (entry.groupName?.trim().isNotEmpty ?? false)
                ? entry.groupName!.trim()
                : 'Order Rule';

    final typeLabel = entry.commissionType.toLowerCase().contains('fixed')
        ? 'Fixed (${formatCurrency(entry.configuredValue)})'
        : '${entry.configuredValue.toStringAsFixed(2)}%';

    return Row(
      children: [
        Expanded(
          child: Text(
            '$targetName • ${entry.ruleSource} ($typeLabel)',
            style: const TextStyle(
              fontSize: 13.5,
              color: SalesCommissionColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          'Eligible: ${formatCurrency(entry.eligibleAmount)}',
          style: const TextStyle(
            fontSize: 13,
            color: SalesCommissionColors.textMuted,
          ),
        ),
        const SizedBox(width: 14),
        Text(
          formatCurrency(entry.commissionAmount),
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: SalesCommissionColors.greenDarkText,
          ),
        ),
      ],
    );
  }
}

class _OrderTypeRow extends StatelessWidget {
  const _OrderTypeRow({
    required this.icon,
    required this.label,
    required this.amount,
  });

  final IconData icon;
  final String label;
  final double amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: SalesCommissionColors.cellBorder),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 25,
                  color: SalesCommissionColors.greenPrimary,
                ),
                const SizedBox(width: 14),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      color: SalesCommissionColors.textNavy,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                formatCurrency(amount),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: SalesCommissionColors.greenPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
