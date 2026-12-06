import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../constants/app_constants.dart';
import '../services/sales_commission_service.dart';
import '../utils/currency.dart';

enum CommissionDateFilter {
  today('Today'),
  last7Days('Last 7 Days'),
  last30Days('Last 30 Days'),
  allTime('All Time');

  final String label;
  const CommissionDateFilter(this.label);
}

class SalesCommissionScreen extends StatefulWidget {
  const SalesCommissionScreen({super.key});

  @override
  State<SalesCommissionScreen> createState() => _SalesCommissionScreenState();
}

class _SalesCommissionScreenState extends State<SalesCommissionScreen> {
  CommissionDateFilter _filter = CommissionDateFilter.allTime;
  bool _loading = true;
  String? _error;
  double _totalBusinessCommission = 0.0;
  List<StaffCommissionSummary> _staff = const [];
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  ({DateTime? start, DateTime? end}) _dateRangeForFilter(CommissionDateFilter f) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (f) {
      case CommissionDateFilter.today:
        return (start: today, end: today);
      case CommissionDateFilter.last7Days:
        return (start: today.subtract(const Duration(days: 6)), end: today);
      case CommissionDateFilter.last30Days:
        return (start: today.subtract(const Duration(days: 29)), end: today);
      case CommissionDateFilter.allTime:
        return (start: null, end: null);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final range = _dateRangeForFilter(_filter);
      final res = await SalesCommissionService.instance.fetchStaffSummary(
        startDate: range.start,
        endDate: range.end,
      );
      if (!mounted) return;
      setState(() {
        _totalBusinessCommission = res.totalCommissionAmount;
        _staff = res.staff;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _openViewDetails(StaffCommissionSummary member) async {
    final range = _dateRangeForFilter(_filter);
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _CommissionDetailsDialog(
        staffMember: member,
        startDate: range.start,
        endDate: range.end,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? _staff
        : _staff
            .where((s) =>
                s.username.toLowerCase().contains(q) ||
                s.role.toLowerCase().contains(q))
            .toList();

    return Container(
      color: AppConstants.posBackground,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppConstants.posGreenLight,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppConstants.posGreenBorder),
                ),
                child: const Icon(
                  Icons.percent_rounded,
                  color: AppConstants.posGreenDark,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sales Commission',
                      style: GoogleFonts.inter(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posTextDark,
                      ),
                    ),
                    Text(
                      'Track staff commission earned across Product, Category, Fixed, and Percentage rules.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: AppConstants.posTextMedium,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppConstants.posBorderMedium),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Total Commission',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.posTextMedium,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatCurrency(_totalBusinessCommission),
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posGreenDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Refresh'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConstants.posGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Filter & Search bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppConstants.posBorderMedium),
            ),
            child: Row(
              children: [
                Wrap(
                  spacing: 8,
                  children: CommissionDateFilter.values.map((f) {
                    final active = _filter == f;
                    return ChoiceChip(
                      label: Text(
                        f.label,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? AppConstants.posGreenDark : AppConstants.posTextDark,
                        ),
                      ),
                      selected: active,
                      selectedColor: AppConstants.posGreenLight,
                      backgroundColor: AppConstants.posBackground,
                      side: BorderSide(
                        color: active ? AppConstants.posGreen : AppConstants.posBorderMedium,
                      ),
                      onSelected: (_) {
                        if (_filter == f) return;
                        setState(() => _filter = f);
                        _load();
                      },
                    );
                  }).toList(),
                ),
                const Spacer(),
                SizedBox(
                  width: 260,
                  height: 38,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Search staff name or role...',
                      hintStyle: GoogleFonts.inter(fontSize: 13, color: AppConstants.posTextLight),
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppConstants.posBorderMedium),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Staff Commission Table
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppConstants.posBorderMedium),
              ),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error_outline_rounded, size: 36, color: AppConstants.posRed),
                              const SizedBox(height: 8),
                              Text(
                                _error!,
                                style: GoogleFonts.inter(color: AppConstants.posRed, fontSize: 14),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(onPressed: _load, child: const Text('Retry')),
                            ],
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Text(
                                'No staff records found for the selected filter.',
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  color: AppConstants.posTextMedium,
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: filtered.length + 1,
                              separatorBuilder: (_, _) => const Divider(height: 1, color: AppConstants.posBorder),
                              itemBuilder: (context, idx) {
                                if (idx == 0) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    child: Row(
                                      children: [
                                        Expanded(flex: 3, child: _colHeader('STAFF NAME')),
                                        Expanded(flex: 2, child: _colHeader('STAFF ROLE')),
                                        Expanded(flex: 2, child: _colHeader('COMMISSION %')),
                                        Expanded(flex: 2, child: _colHeader('TOTAL COMMISSION AMOUNT')),
                                        const SizedBox(width: 140, child: Align(alignment: Alignment.centerRight, child: Text(''))),
                                      ],
                                    ),
                                  );
                                }
                                final s = filtered[idx - 1];
                                return Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 3,
                                        child: Row(
                                          children: [
                                            CircleAvatar(
                                              radius: 17,
                                              backgroundColor: AppConstants.posGreenLight,
                                              child: Text(
                                                s.username.isNotEmpty ? s.username[0].toUpperCase() : 'U',
                                                style: GoogleFonts.inter(
                                                  fontWeight: FontWeight.w700,
                                                  color: AppConstants.posGreenDark,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  s.username,
                                                  style: GoogleFonts.inter(
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                    color: AppConstants.posTextDark,
                                                  ),
                                                ),
                                                Text(
                                                  '${s.orderCount} completed order(s)',
                                                  style: GoogleFonts.inter(
                                                    fontSize: 12,
                                                    color: AppConstants.posTextMedium,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: s.role == 'Admin'
                                                  ? const Color(0xFFFEF3C7)
                                                  : const Color(0xFFF3F4F6),
                                              borderRadius: BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              s.role,
                                              style: GoogleFonts.inter(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: s.role == 'Admin'
                                                    ? const Color(0xFF92400E)
                                                    : AppConstants.posTextDark,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          s.salesCommissionPercentage != null
                                              ? '${s.salesCommissionPercentage!.toStringAsFixed(2)}%'
                                              : '—',
                                          style: GoogleFonts.inter(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w500,
                                            color: AppConstants.posTextMedium,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          formatCurrency(s.totalCommissionAmount),
                                          style: GoogleFonts.inter(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppConstants.posGreenDark,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 140,
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: OutlinedButton(
                                            onPressed: () => _openViewDetails(s),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: AppConstants.posGreenDark,
                                              side: const BorderSide(color: AppConstants.posGreenBorder),
                                              backgroundColor: AppConstants.posGreenLight,
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                            ),
                                            child: Text(
                                              'View Details',
                                              style: GoogleFonts.inter(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _colHeader(String label) {
    return Text(
      label,
      style: GoogleFonts.inter(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: AppConstants.posTextMedium,
      ),
    );
  }
}

class _CommissionDetailsDialog extends StatefulWidget {
  final StaffCommissionSummary staffMember;
  final DateTime? startDate;
  final DateTime? endDate;

  const _CommissionDetailsDialog({
    required this.staffMember,
    this.startDate,
    this.endDate,
  });

  @override
  State<_CommissionDetailsDialog> createState() => _CommissionDetailsDialogState();
}

class _CommissionDetailsDialogState extends State<_CommissionDetailsDialog> {
  bool _loading = true;
  String? _error;
  StaffCommissionDetailsResult? _details;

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
    try {
      final res = await SalesCommissionService.instance.fetchStaffDetails(
        widget.staffMember.userId,
        startDate: widget.startDate,
        endDate: widget.endDate,
      );
      if (!mounted) return;
      setState(() {
        _details = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.staffMember;
    final d = _details;

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: AppConstants.posGreenLight,
                    child: Text(
                      s.username.isNotEmpty ? s.username[0].toUpperCase() : 'U',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        color: AppConstants.posGreenDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.username} — Commission Details',
                          style: GoogleFonts.inter(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.posTextDark,
                          ),
                        ),
                        Text(
                          'Role: ${s.role}',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: AppConstants.posTextMedium,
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
              const SizedBox(height: 18),

              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      _error!,
                      style: GoogleFonts.inter(color: AppConstants.posRed),
                    ),
                  ),
                )
              else if (d != null) ...[
                // 4 Required Summary Cards
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 3.1,
                  children: [
                    _metricCard(
                      'Product-based Commission Earned',
                      formatCurrency(d.productBasedCommissionEarned),
                      const Color(0xFFEFF6FF),
                      const Color(0xFF1D4ED8),
                    ),
                    _metricCard(
                      'Fixed Amount Commission Earned',
                      formatCurrency(d.fixedAmountCommissionEarned),
                      const Color(0xFFFFFBEB),
                      const Color(0xFFB45309),
                    ),
                    _metricCard(
                      'Percentage-based Commission Earned',
                      formatCurrency(d.percentageBasedCommissionEarned),
                      const Color(0xFFF3E8FF),
                      const Color(0xFF7E22CE),
                    ),
                    _metricCard(
                      'Total Commission Earned',
                      formatCurrency(d.totalCommissionEarned),
                      AppConstants.posGreenLight,
                      AppConstants.posGreenDark,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  'Completed Order Commission History (${d.entries.length})',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.posTextDark,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: d.entries.isEmpty
                      ? Center(
                          child: Text(
                            'No commission entries recorded in this date range.',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: AppConstants.posTextMedium,
                            ),
                          ),
                        )
                      : Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: AppConstants.posBorderMedium),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListView.separated(
                            itemCount: d.entries.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1, color: AppConstants.posBorder),
                            itemBuilder: (_, idx) {
                              final e = d.entries[idx];
                              final ruleLabel = e.groupName?.isNotEmpty == true
                                  ? e.groupName!
                                  : (e.ruleSource == 'staff_user'
                                      ? 'Staff ${e.configuredValue.toStringAsFixed(2)}%'
                                      : 'Business Sales Commission (${e.commissionType})');
                              return ListTile(
                                dense: true,
                                title: Text(
                                  '${e.orderNumber} (${e.orderType}) • ${e.productName ?? 'Order Rule'}',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppConstants.posTextDark,
                                  ),
                                ),
                                subtitle: Text(
                                  '$ruleLabel • ${e.commissionType} • Eligible: ${formatCurrency(e.eligibleAmount)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    color: AppConstants.posTextMedium,
                                  ),
                                ),
                                trailing: Text(
                                  formatCurrency(e.commissionAmount),
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppConstants.posGreenDark,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _metricCard(String title, String value, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fg.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
