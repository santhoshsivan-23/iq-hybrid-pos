import 'dart:collection';
import 'package:flutter/material.dart';
import '../services/sales_commission_service.dart';
import '../widgets/sales_commission_chart.dart';

/// Date presets available on both the Sales Commission Group screen and the
/// individual Staff Commission Details screen.
enum CommissionDateFilter {
  today('Today'),
  last7Days('Last 7 Days'),
  last30Days('Last 30 Days'),
  thisMonth('This Month'),
  allTime('All Time'),
  custom('Custom Range');

  const CommissionDateFilter(this.label);
  final String label;
}

const List<String> _kShortMonthNames = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Formats [date] as `06 Dec 2026`.
String formatCommissionFullDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = _kShortMonthNames[date.month - 1];
  return '$day $month ${date.year}';
}

/// Formats [date] as `06 Dec`.
String formatCommissionDayMonth(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = _kShortMonthNames[date.month - 1];
  return '$day $month';
}

/// Resolves inclusive local start/end boundaries for [filter].
({DateTime? startDate, DateTime? endDate}) dateRangeForCommissionFilter(
  CommissionDateFilter filter, {
  DateTime? now,
  DateTimeRange? customRange,
}) {
  final anchor = now ?? DateTime.now();
  final endOfToday = DateTime(
    anchor.year,
    anchor.month,
    anchor.day,
    23,
    59,
    59,
  );
  final startOfToday = DateTime(anchor.year, anchor.month, anchor.day);

  switch (filter) {
    case CommissionDateFilter.today:
      return (startDate: startOfToday, endDate: endOfToday);
    case CommissionDateFilter.last7Days:
      return (
        startDate: startOfToday.subtract(const Duration(days: 6)),
        endDate: endOfToday,
      );
    case CommissionDateFilter.last30Days:
      return (
        startDate: startOfToday.subtract(const Duration(days: 29)),
        endDate: endOfToday,
      );
    case CommissionDateFilter.thisMonth:
      return (
        startDate: DateTime(anchor.year, anchor.month, 1),
        endDate: endOfToday,
      );
    case CommissionDateFilter.allTime:
      return (startDate: null, endDate: null);
    case CommissionDateFilter.custom:
      final range = customRange ??
          DateTimeRange(start: startOfToday, end: endOfToday);
      return (
        startDate: DateTime(
          range.start.year,
          range.start.month,
          range.start.day,
        ),
        endDate: DateTime(
          range.end.year,
          range.end.month,
          range.end.day,
          23,
          59,
          59,
        ),
      );
  }
}

/// Label used inside the date filter dropdown (`Today (06 Dec 2026)`, etc.).
String formatCommissionDropdownOptionLabel(
  CommissionDateFilter filter, {
  DateTime? now,
  DateTimeRange? customRange,
}) {
  final anchor = now ?? DateTime.now();
  switch (filter) {
    case CommissionDateFilter.today:
      return 'Today (${formatCommissionFullDate(anchor)})';
    case CommissionDateFilter.custom:
      if (customRange != null) {
        return '${formatCommissionDayMonth(customRange.start)} - ${formatCommissionFullDate(customRange.end)}';
      }
      return filter.label;
    default:
      return filter.label;
  }
}

/// Short context label for section headings (`Today`, `Last 7 Days`, etc.).
String formatCommissionFilterShortLabel(
  CommissionDateFilter filter, {
  DateTimeRange? customRange,
}) {
  if (filter == CommissionDateFilter.custom && customRange != null) {
    return '${formatCommissionDayMonth(customRange.start)} – ${formatCommissionDayMonth(customRange.end)}';
  }
  return filter.label;
}

/// Header date display for the staff profile banner:
/// `Date : 06 Dec 2026 (Today)` or `Date : 01 Dec 2026 – 06 Dec 2026 (Custom Range)`.
String formatCommissionBannerDateLabel(
  CommissionDateFilter filter, {
  DateTime? now,
  DateTimeRange? customRange,
}) {
  final anchor = now ?? DateTime.now();
  final range = dateRangeForCommissionFilter(
    filter,
    now: anchor,
    customRange: customRange,
  );
  if (filter == CommissionDateFilter.today) {
    return 'Date : ${formatCommissionFullDate(anchor)} (Today)';
  }
  if (filter == CommissionDateFilter.allTime ||
      range.startDate == null ||
      range.endDate == null) {
    return 'Date : All Time';
  }
  return 'Date : ${formatCommissionFullDate(range.startDate!)} – ${formatCommissionFullDate(range.endDate!)} (${filter.label})';
}

/// Formats an order number consistently with a leading `#`.
String formatCommissionOrderNumber(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '#-';
  return trimmed.startsWith('#') ? trimmed : '#$trimmed';
}

/// Normalizes backend order types (`DineIn`, `QuickSale`, etc.) into display labels.
String normalizeCommissionOrderType(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return 'Other';
  final normalized = trimmed.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
  switch (normalized) {
    case 'dinein':
      return 'Dine-In';
    case 'quicksale':
    case 'pos':
      return 'Quick Sale';
    case 'takeaway':
    case 'pickup':
      return 'Takeaway';
    case 'delivery':
      return 'Delivery';
    default:
      return trimmed;
  }
}

/// Represents all commission ledger rules applied to a single order for a staff member.
class StaffOrderCommissionGroup {
  const StaffOrderCommissionGroup({
    required this.orderId,
    required this.orderNumber,
    required this.displayOrderNumber,
    required this.rawOrderType,
    required this.orderTypeLabel,
    required this.productValue,
    required this.commissionAmount,
    required this.createdAt,
    required this.entries,
  });

  final int orderId;
  final String orderNumber;
  final String displayOrderNumber;
  final String rawOrderType;
  final String orderTypeLabel;
  final double productValue;
  final double commissionAmount;
  final String? createdAt;
  final List<CommissionLedgerEntry> entries;
}

/// Groups flat [CommissionLedgerEntry] rows into distinct per-order summaries,
/// preserving the backend's newest-first ordering.
List<StaffOrderCommissionGroup> groupCommissionEntriesByOrder(
  List<CommissionLedgerEntry> entries,
) {
  final grouped = LinkedHashMap<String, List<CommissionLedgerEntry>>();
  for (final entry in entries) {
    final key =
        entry.orderId != 0 ? 'id:${entry.orderId}' : 'num:${entry.orderNumber}';
    grouped.putIfAbsent(key, () => <CommissionLedgerEntry>[]).add(entry);
  }

  return grouped.values.map((group) {
    final first = group.first;
    final maxGrandTotal = group.fold<double>(
      0.0,
      (best, item) => item.orderGrandTotal > best ? item.orderGrandTotal : best,
    );
    final eligibleSum = group.fold<double>(
      0.0,
      (sum, item) => sum + item.eligibleAmount,
    );
    final totalCommission = group.fold<double>(
      0.0,
      (sum, item) => sum + item.commissionAmount,
    );

    return StaffOrderCommissionGroup(
      orderId: first.orderId,
      orderNumber: first.orderNumber,
      displayOrderNumber: formatCommissionOrderNumber(first.orderNumber),
      rawOrderType: first.orderType,
      orderTypeLabel: normalizeCommissionOrderType(first.orderType),
      productValue: maxGrandTotal > 0 ? maxGrandTotal : eligibleSum,
      commissionAmount: totalCommission,
      createdAt: first.createdAt,
      entries: List<CommissionLedgerEntry>.unmodifiable(group),
    );
  }).toList(growable: false);
}

/// Extra order type entry beyond Dine-In and Quick Sale.
class OrderTypeCommissionItem {
  const OrderTypeCommissionItem({
    required this.label,
    required this.amount,
  });

  final String label;
  final double amount;
}

/// Order-type commission split for the right-hand card on the details screen.
class OrderTypeCommissionBreakdown {
  const OrderTypeCommissionBreakdown({
    required this.dineInAmount,
    required this.quickSaleAmount,
    required this.otherTypes,
    required this.totalAmount,
  });

  final double dineInAmount;
  final double quickSaleAmount;
  final List<OrderTypeCommissionItem> otherTypes;
  final double totalAmount;
}

/// Computes commission totals grouped by normalized order type.
OrderTypeCommissionBreakdown computeOrderTypeBreakdown(
  List<CommissionLedgerEntry> entries, {
  double? authoritativeTotal,
}) {
  final totals = LinkedHashMap<String, double>();
  var entriesSum = 0.0;
  for (final entry in entries) {
    final label = normalizeCommissionOrderType(entry.orderType);
    totals[label] = (totals[label] ?? 0.0) + entry.commissionAmount;
    entriesSum += entry.commissionAmount;
  }

  final dineInAmount = totals['Dine-In'] ?? 0.0;
  final quickSaleAmount = totals['Quick Sale'] ?? 0.0;
  final otherTypes = totals.entries
      .where(
        (e) =>
            e.key != 'Dine-In' &&
            e.key != 'Quick Sale' &&
            e.value.abs() > 0.0001,
      )
      .map((e) => OrderTypeCommissionItem(label: e.key, amount: e.value))
      .toList(growable: false);

  return OrderTypeCommissionBreakdown(
    dineInAmount: dineInAmount,
    quickSaleAmount: quickSaleAmount,
    otherTypes: otherTypes,
    totalAmount: authoritativeTotal ?? entriesSum,
  );
}

/// Builds 7 consecutive daily [CommissionChartPoint] entries ending on [endDate].
List<CommissionChartPoint> buildLast7DaysCommissionPoints(
  List<CommissionLedgerEntry> entries, {
  DateTime? endDate,
}) {
  final anchor = endDate ?? DateTime.now();
  final endDay = DateTime(anchor.year, anchor.month, anchor.day);

  final commissionByDay = <DateTime, double>{};
  final orderSalesByDay = <DateTime, Map<String, double>>{};

  for (final entry in entries) {
    final rawCreatedAt = entry.createdAt;
    if (rawCreatedAt == null || rawCreatedAt.trim().isEmpty) continue;
    final parsed = DateTime.tryParse(rawCreatedAt)?.toLocal();
    if (parsed == null) continue;
    final dayKey = DateTime(parsed.year, parsed.month, parsed.day);
    commissionByDay[dayKey] =
        (commissionByDay[dayKey] ?? 0.0) + entry.commissionAmount;

    final orderKey =
        entry.orderId != 0 ? 'id:${entry.orderId}' : 'num:${entry.orderNumber}';
    final dayOrders =
        orderSalesByDay.putIfAbsent(dayKey, () => <String, double>{});
    final currentOrderSales = dayOrders[orderKey] ?? 0.0;
    if (entry.orderGrandTotal > currentOrderSales) {
      dayOrders[orderKey] = entry.orderGrandTotal;
    }
  }

  final points = <CommissionChartPoint>[];
  for (var offset = 6; offset >= 0; offset--) {
    final day = endDay.subtract(Duration(days: offset));
    final amount = commissionByDay[day] ?? 0.0;
    final daySalesMap = orderSalesByDay[day];
    final salesTotal = daySalesMap == null
        ? 0.0
        : daySalesMap.values.fold<double>(0.0, (s, v) => s + v);
    final pct = salesTotal > 0 ? (amount / salesTotal) * 100.0 : 0.0;

    points.add(
      CommissionChartPoint(
        label: formatCommissionDayMonth(day),
        amount: amount,
        percentage: pct,
      ),
    );
  }
  return points;
}
