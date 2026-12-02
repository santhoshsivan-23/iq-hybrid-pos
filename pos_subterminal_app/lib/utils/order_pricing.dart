import 'dart:math' as math;

import '../models/tax_model.dart';

/// Item input descriptor passed to [OrderPricing.computeTotals] for item-level
/// proportional tax allocation.
class OrderPricingItem {
  final int? productId;
  final double lineSubtotal;

  const OrderPricingItem({
    this.productId,
    required this.lineSubtotal,
  });

  Map<String, dynamic> toJson() => {
        if (productId != null) 'product_id': productId,
        'line_subtotal': lineSubtotal,
      };
}

/// Complete Sub-Terminal financial breakdown matching POS Front-End
/// (`OrderPricing` tax-group + round-off logic), deliberately excluding
/// Discounts and Coupons per Sub-Terminal requirements.
class OrderPricingBreakdown {
  final double subtotal;
  final double taxableSubtotal;
  final double taxPercentage;
  final double taxAmount;
  final double totalIncludingGst;
  final double grandTotal;
  final double originalAmount;
  final double roundOffAmount;
  final double payableAmount;
  final int? taxGroupId;
  final String? taxGroupName;
  final List<OrderTaxBreakdownItem> taxBreakdown;
  final List<ItemTaxBreakdown> itemTaxBreakdowns;

  const OrderPricingBreakdown({
    required this.subtotal,
    required this.taxableSubtotal,
    required this.taxPercentage,
    required this.taxAmount,
    required this.totalIncludingGst,
    required this.grandTotal,
    double? originalAmount,
    double? roundOffAmount,
    double? payableAmount,
    this.taxGroupId,
    this.taxGroupName,
    this.taxBreakdown = const [],
    this.itemTaxBreakdowns = const [],
  })  : originalAmount = originalAmount ?? grandTotal,
        roundOffAmount = roundOffAmount ?? 0.0,
        payableAmount = payableAmount ?? grandTotal;

  bool get hasRoundOff => roundOffAmount.abs() > 0.0001;
  bool get hasDetailedTaxes => hasDetailedTaxBreakdown(taxBreakdown);
  bool get hasTaxGroup =>
      taxGroupId != null &&
      taxGroupId! > 0 &&
      taxGroupName != null &&
      taxGroupName!.isNotEmpty;
}

/// Pure pricing & multi-tax utilities matching POS Front-End's `OrderPricing`,
/// excluding manual discounts and coupons.
class OrderPricing {
  OrderPricing._();

  static double _roundPct(double n) => double.parse(n.toStringAsFixed(4));

  static double round2(double value) {
    if (!value.isFinite) return 0.0;
    final adjusted = value + (value >= 0 ? 1e-9 : -1e-9);
    final r = (adjusted * 100.0).roundToDouble() / 100.0;
    return r == 0.0 ? 0.0 : r;
  }

  /// Deterministic largest-remainder allocator in integer paise so the allocated
  /// item shares sum to [targetAmount] with zero penny drift.
  static List<double> allocateProportionalPaise(
    double targetAmount,
    List<double> weights,
  ) {
    final n = weights.length;
    if (n == 0) return const [];
    final targetPaise = math.max(0, (round2(targetAmount) * 100).round());
    if (targetPaise == 0) return List<double>.filled(n, 0.0);

    final weightPaise = weights
        .map((w) => math.max(0, (round2(w) * 100).round()))
        .toList();
    final totalWeight = weightPaise.fold<int>(0, (s, v) => s + v);
    if (totalWeight <= 0) {
      final base = targetPaise ~/ n;
      final rem = targetPaise % n;
      return List<double>.generate(
        n,
        (idx) => round2((base + (idx < rem ? 1 : 0)) / 100.0),
      );
    }

    final floors = List<int>.filled(n, 0);
    final rems = List<int>.filled(n, 0);
    int used = 0;
    for (int i = 0; i < n; i++) {
      final prod = targetPaise * weightPaise[i];
      final fl = prod ~/ totalWeight;
      floors[i] = fl;
      rems[i] = prod % totalWeight;
      used += fl;
    }

    final leftover = targetPaise - used;
    if (leftover > 0) {
      final order = List<int>.generate(n, (i) => i)
        ..sort((a, b) {
          if (rems[b] != rems[a]) return rems[b].compareTo(rems[a]);
          return a.compareTo(b);
        });
      for (int k = 0; k < leftover && k < n; k++) {
        floors[order[k]] += 1;
      }
    }

    return floors.map((p) => round2(p / 100.0)).toList();
  }

  static ({
    double taxAmount,
    List<OrderTaxBreakdownItem> taxBreakdown,
    List<ItemTaxBreakdown> itemBreakdowns,
    double effectiveTaxPercentage,
    int? taxGroupId,
    String? taxGroupName,
  }) computeMultiTaxBreakdown({
    TaxGroupModel? taxGroup,
    List<OrderPricingItem>? items,
    required double taxableSubtotal,
    required double fallbackTaxPercentage,
  }) {
    final tSub = round2(math.max(0.0, taxableSubtotal));
    final tPct = _roundPct(math.max(0.0, fallbackTaxPercentage));

    final activeGroupTaxes = taxGroup != null && taxGroup.status != 'Inactive'
        ? taxGroup.taxes
            .where((t) => t.status != 'Inactive')
            .toList(growable: false)
        : const <TaxItemModel>[];
    final hasGroup = taxGroup != null && activeGroupTaxes.isNotEmpty;

    final rawList = hasGroup
        ? activeGroupTaxes
        : (tPct > 0
            ? [
                TaxItemModel(
                  id: null,
                  name: 'Tax',
                  percentage: tPct,
                  isDefault: true,
                ),
              ]
            : const <TaxItemModel>[]);

    final seenKeys = <String>{};
    final taxBreakdown = <OrderTaxBreakdownItem>[];
    int totalTaxPaise = 0;
    double rateSum = 0.0;

    for (final rawTax in rawList) {
      final pct = _roundPct(math.max(0.0, rawTax.percentage));
      final tid = (rawTax.id != null && rawTax.id! > 0) ? rawTax.id : null;
      final tName = rawTax.name.trim().isNotEmpty ? rawTax.name.trim() : 'Tax';
      final isDef = rawTax.isDefault || (tid == null && !hasGroup);
      final key = tid != null
          ? 'id:$tid'
          : (isDef ? 'default:$pct' : 'custom:${tName.toLowerCase()}:$pct');

      if (!seenKeys.add(key)) continue;
      rateSum = _roundPct(rateSum + pct);

      final compTaxAmt = round2(tSub * (pct / 100.0));
      totalTaxPaise += (compTaxAmt * 100).round();

      taxBreakdown.add(
        OrderTaxBreakdownItem(
          taxId: tid,
          name: tName,
          percentage: pct,
          taxableAmount: tSub,
          taxAmount: compTaxAmt,
          isDefault: isDef,
        ),
      );
    }

    final totalTax = round2(totalTaxPaise / 100.0);
    final effectivePct = hasGroup ? rateSum : tPct;
    final resolvedGroupId = hasGroup && taxGroup.id > 0 ? taxGroup.id : null;
    final resolvedGroupName =
        hasGroup && taxGroup.name.trim().isNotEmpty ? taxGroup.name.trim() : null;

    var itemBreakdowns = const <ItemTaxBreakdown>[];
    if (items != null && items.isNotEmpty) {
      final lineTotals = items
          .map((it) => round2(math.max(0.0, it.lineSubtotal)))
          .toList();
      final itemTaxables = allocateProportionalPaise(tSub, lineTotals);
      final perItemBuckets = List<List<OrderTaxBreakdownItem>>.generate(
        items.length,
        (_) => <OrderTaxBreakdownItem>[],
      );

      for (final comp in taxBreakdown) {
        final allocated =
            allocateProportionalPaise(comp.taxAmount, itemTaxables);
        for (int idx = 0; idx < items.length; idx++) {
          perItemBuckets[idx].add(
            OrderTaxBreakdownItem(
              taxId: comp.taxId,
              name: comp.name,
              percentage: comp.percentage,
              taxableAmount: itemTaxables[idx],
              taxAmount: allocated[idx],
              isDefault: comp.isDefault,
            ),
          );
        }
      }

      itemBreakdowns = List<ItemTaxBreakdown>.generate(items.length, (idx) {
        final bucket = perItemBuckets[idx];
        final itemTaxSum =
            round2(bucket.fold<double>(0.0, (s, x) => s + x.taxAmount));
        return ItemTaxBreakdown(
          taxGroupId: resolvedGroupId,
          taxGroupName: resolvedGroupName,
          taxableAmount: itemTaxables[idx],
          totalTaxAmount: itemTaxSum,
          taxes: bucket,
        );
      });
    }

    return (
      taxAmount: totalTax,
      taxBreakdown: taxBreakdown,
      itemBreakdowns: itemBreakdowns,
      effectiveTaxPercentage: effectivePct,
      taxGroupId: resolvedGroupId,
      taxGroupName: resolvedGroupName,
    );
  }

  /// Integer-cents exact round-off matching POS Front-End & backend rules.
  static ({double originalAmount, double roundOffAmount, double payableAmount})
      computeRoundOff({
    required double amount,
    required bool enabled,
    required String type,
    required double value,
  }) {
    if (!amount.isFinite || amount <= 0) {
      return (originalAmount: 0.0, roundOffAmount: 0.0, payableAmount: 0.0);
    }
    final orig = round2(amount);
    if (!enabled) {
      return (originalAmount: orig, roundOffAmount: 0.0, payableAmount: orig);
    }

    final step = value > 0 ? value : 0.05;
    final amountCents = (orig * 100).round();
    final stepCents = (step * 100).round();

    int roundedCents;
    if (type.toLowerCase().contains('down')) {
      roundedCents = (amountCents / stepCents).floor() * stepCents;
    } else {
      roundedCents = (amountCents / stepCents).ceil() * stepCents;
    }

    final diffCents = roundedCents - amountCents;
    return (
      originalAmount: amountCents / 100.0,
      roundOffAmount: diffCents / 100.0,
      payableAmount: roundedCents / 100.0,
    );
  }

  static OrderPricingBreakdown computeTotals({
    required double subtotal,
    double taxPercentage = 5.0,
    TaxGroupModel? taxGroup,
    bool roundOffEnabled = false,
    String roundOffType = 'Round Up',
    double roundOffValue = 0.05,
    List<OrderPricingItem>? items,
  }) {
    final s = round2(math.max(0.0, subtotal));
    final tPct = round2(math.max(0.0, taxPercentage));
    final taxableSubtotal = s;

    final taxCalc = computeMultiTaxBreakdown(
      taxGroup: taxGroup,
      items: items,
      taxableSubtotal: taxableSubtotal,
      fallbackTaxPercentage: tPct,
    );
    final taxAmount = taxCalc.taxAmount;
    final totalIncludingGst = round2(taxableSubtotal + taxAmount);
    final ro = computeRoundOff(
      amount: totalIncludingGst,
      enabled: roundOffEnabled,
      type: roundOffType,
      value: roundOffValue,
    );

    return OrderPricingBreakdown(
      subtotal: s,
      taxableSubtotal: taxableSubtotal,
      taxPercentage: taxCalc.effectiveTaxPercentage,
      taxAmount: taxAmount,
      totalIncludingGst: totalIncludingGst,
      grandTotal: ro.payableAmount,
      originalAmount: ro.originalAmount,
      roundOffAmount: ro.roundOffAmount,
      payableAmount: ro.payableAmount,
      taxGroupId: taxCalc.taxGroupId,
      taxGroupName: taxCalc.taxGroupName,
      taxBreakdown: taxCalc.taxBreakdown,
      itemTaxBreakdowns: taxCalc.itemBreakdowns,
    );
  }
}
