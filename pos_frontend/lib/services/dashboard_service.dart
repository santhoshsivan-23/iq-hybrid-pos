import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../constants/app_constants.dart';
import '../models/dashboard_model.dart';
import 'auth_service.dart';
import 'firebase_service.dart';

/// Raised when a dashboard endpoint is unreachable or answers with an error.
///
/// The screen catches this to render its error state, so every failure mode
/// (network down, 500, malformed body) arrives through one channel.
class DashboardException implements Exception {
  final String message;
  const DashboardException(this.message);

  @override
  String toString() => message;
}

/// One page of the Recent Orders table plus its pagination metadata.
class RecentOrdersPage {
  final List<RecentOrder> orders;
  final PaginationMeta pagination;

  const RecentOrdersPage({required this.orders, required this.pagination});
}

class DashboardService {
  DashboardService._();
  static final DashboardService instance = DashboardService._();

  static const Duration _timeout = Duration(seconds: 15);

  /// HTTP client used for every call. Swappable so widget tests can serve
  /// canned payloads without a running backend.
  @visibleForTesting
  http.Client client = http.Client();

  Map<String, dynamic>? _cachedTodaySummary;
  Map<String, dynamic>? _cachedPrevSummary;
  String? _cachedDate;
  DateTime? _cacheTimestamp;
  Future<List<Map<String, dynamic>?>>? _inFlightPairFetch;

  @visibleForTesting
  void clearCache() {
    _cachedTodaySummary = null;
    _cachedPrevSummary = null;
    _cachedDate = null;
    _cacheTimestamp = null;
    _inFlightPairFetch = null;
  }

  Future<String> _resolveBusinessId() async {
    final user = await AuthService.instance.getStoredUser();
    final id = user?.businessId.trim() ?? '';
    return id.isEmpty ? '100' : id;
  }

  String _dateOf(dynamic createdAt) {
    if (createdAt == null) return '';
    if (createdAt is String) {
      return createdAt.length >= 10 ? createdAt.substring(0, 10) : createdAt;
    }
    try {
      if (createdAt is DateTime) {
        return '${createdAt.year.toString().padLeft(4, '0')}-${createdAt.month.toString().padLeft(2, '0')}-${createdAt.day.toString().padLeft(2, '0')}';
      }
      final dynamic ts = createdAt;
      final dt = ts.toDate();
      if (dt is DateTime) {
        return '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      }
    } catch (_) {}
    return '';
  }

  Future<List<Map<String, dynamic>>> _fetchFirebaseOrders(String businessId) async {
    final snapshot = await PosFirebaseService.instance.firestore
        .collection('businesses')
        .doc(businessId)
        .collection('orders')
        .get();

    return snapshot.docs.map((doc) {
      final data = doc.data();
      return {
        ...data,
        'id': data['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 1000000),
        'order_id': data['order_id'] ?? data['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 1000000),
      };
    }).toList();
  }

  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) async {
    final uri = Uri.parse('${AppConstants.baseUrl}$path').replace(
      queryParameters: query.isEmpty ? null : query,
    );

    late final http.Response response;
    try {
      response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(_timeout);
    } catch (e) {
      throw const DashboardException('Could not reach the server. Check your connection.');
    }

    if (response.statusCode != 200) {
      throw DashboardException('Server error (${response.statusCode}). Please try again.');
    }

    late final Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw const DashboardException('Received an unexpected response from the server.');
    }

    if (body['success'] != true) {
      throw DashboardException(body['message'] as String? ?? 'Request failed.');
    }

    return body;
  }

  /// Summary metrics for [date] (defaults to today on the server).
  Future<DashboardSummary> getSummary({String? date}) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getSummaryFirebase(date: date);
    }

    final body = await _get('/api/dashboard/summary', {
      if (date != null && date.isNotEmpty) 'date': date,
    });
    return DashboardSummary.fromJson(body);
  }

  Future<List<Map<String, dynamic>?>> _getDailySummaryPair({
    required String businessId,
    required String targetDate,
    required String prevDate,
  }) async {
    final now = DateTime.now();
    if (_cachedDate == targetDate &&
        _cacheTimestamp != null &&
        now.difference(_cacheTimestamp!) < const Duration(seconds: 15)) {
      return [_cachedTodaySummary, _cachedPrevSummary];
    }

    if (_inFlightPairFetch != null) {
      return _inFlightPairFetch!;
    }

    _inFlightPairFetch = () async {
      try {
        final firestore = PosFirebaseService.instance.firestore;
        final summariesRef = firestore
            .collection('businesses')
            .doc(businessId)
            .collection('daily_summaries');

        // ── EXACTLY 2 CONCURRENT DOCUMENT READS (< 100ms) ──
        final snaps = await Future.wait([
          summariesRef.doc(targetDate).get(),
          summariesRef.doc(prevDate).get(),
        ]);

        final targetSnap = snaps[0];
        final prevSnap = snaps[1];

        Map<String, dynamic>? targetData;
        if (targetSnap.exists) {
          targetData = targetSnap.data();
        } else {
          targetData = await _computeDailySummaryFromOrders(businessId, targetDate);
          if (targetData != null) {
            summariesRef.doc(targetDate).set(targetData, SetOptions(merge: true)).catchError((_) {});
          }
        }

        Map<String, dynamic>? prevData;
        if (prevSnap.exists) {
          prevData = prevSnap.data();
        }

        _cachedTodaySummary = targetData;
        _cachedPrevSummary = prevData;
        _cachedDate = targetDate;
        _cacheTimestamp = DateTime.now();

        return [targetData, prevData];
      } finally {
        _inFlightPairFetch = null;
      }
    }();

    return _inFlightPairFetch!;
  }

  Future<DashboardSummary> _getSummaryFirebase({String? date}) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final targetDate = (date != null && date.isNotEmpty) ? date : todayStr;

      final parsed = DateTime.tryParse(targetDate) ?? now;
      final prevDt = parsed.subtract(const Duration(days: 1));
      final prevDate =
          '${prevDt.year.toString().padLeft(4, '0')}-${prevDt.month.toString().padLeft(2, '0')}-${prevDt.day.toString().padLeft(2, '0')}';

      // ── EXACTLY 2 DOCUMENT READS (< 100ms) ──
      final pair = await _getDailySummaryPair(
        businessId: businessId,
        targetDate: targetDate,
        prevDate: prevDate,
      );

      final data = pair[0] ?? {};
      final prevData = pair[1] ?? {};

      final totalSales = AppConstants.parseDouble(data['total_sales'] ?? data['totalSales']);
      final totalRevenue = AppConstants.parseDouble(data['total_revenue'] ?? data['totalRevenue']);
      final totalOrders = AppConstants.parseInt(data['total_orders'] ?? data['totalOrders']);
      final completedOrders = AppConstants.parseInt(data['completed_orders'] ?? data['completedOrders']);
      final totalDiscount = AppConstants.parseDouble(data['total_discount'] ?? data['totalDiscount']);
      final totalTax = AppConstants.parseDouble(data['total_tax'] ?? data['totalTax']);
      final netSales = AppConstants.parseDouble(data['net_sales'] ?? data['netSales']);
      final avgOrderValue = AppConstants.parseDouble(data['avg_order_value'] ?? data['avgOrderValue']);
      final discountRate = AppConstants.parseDouble(data['discount_rate'] ?? data['discountRate']);
      final taxRate = AppConstants.parseDouble(data['tax_rate'] ?? data['taxRate']);

      TopProduct? topProd;
      final topProdsRaw = data['top_products'];
      if (topProdsRaw is List && topProdsRaw.isNotEmpty) {
        final first = topProdsRaw.first;
        if (first is Map) {
          topProd = TopProduct(
            rank: 1,
            name: first['name']?.toString() ?? first['product_name']?.toString() ?? 'Top Product',
            quantity: AppConstants.parseInt(first['units_sold'] ?? first['unitsSold'], 1),
            revenue: AppConstants.parseDouble(first['revenue']),
            growth: 0.0,
          );
        }
      }

      // Previous-day metrics
      final prevSales = AppConstants.parseDouble(prevData['total_sales'] ?? prevData['totalSales']);
      final prevRevenue = AppConstants.parseDouble(prevData['total_revenue'] ?? prevData['totalRevenue']);
      final prevTotalOrders = AppConstants.parseInt(prevData['total_orders'] ?? prevData['totalOrders']);
      final prevNetSales = AppConstants.parseDouble(prevData['net_sales'] ?? prevData['netSales']);
      final prevAvgOrderValue = AppConstants.parseDouble(prevData['avg_order_value'] ?? prevData['avgOrderValue']);

      final salesGrowth = prevSales > 0 ? ((totalSales - prevSales) / prevSales * 100) : 0.0;
      final revenueGrowth = prevRevenue > 0 ? ((totalRevenue - prevRevenue) / prevRevenue * 100) : 0.0;
      final ordersGrowth = prevTotalOrders > 0 ? ((totalOrders - prevTotalOrders) / prevTotalOrders * 100) : 0.0;
      final netSalesGrowth = prevNetSales > 0 ? ((netSales - prevNetSales) / prevNetSales * 100) : 0.0;

      return DashboardSummary(
        date: targetDate,
        totalSales: totalSales,
        totalOrders: totalOrders,
        completedOrders: completedOrders,
        totalRevenue: totalRevenue,
        avgOrderValue: avgOrderValue,
        totalDiscount: totalDiscount,
        totalTax: totalTax,
        netSales: netSales,
        discountRate: discountRate,
        taxRate: taxRate,
        topProduct: topProd,
        prevAvgOrderValue: prevAvgOrderValue,
        prevTotalOrders: prevTotalOrders,
        salesGrowth: salesGrowth,
        revenueGrowth: revenueGrowth,
        ordersGrowth: ordersGrowth,
        netSalesGrowth: netSalesGrowth,
      );
    } catch (e) {
      throw DashboardException('Error calculating summary from Firebase: $e');
    }
  }

  Future<Map<String, dynamic>?> _computeDailySummaryFromOrders(
    String businessId,
    String targetDate,
  ) async {
    try {
      final orders = await _fetchFirebaseOrders(businessId);
      final dayOrders = orders.where((o) => _dateOf(o['created_at']) == targetDate).toList();
      if (dayOrders.isEmpty) return null;

      final completed = dayOrders.where((o) => o['order_status']?.toString() == 'Completed').toList();
      double totalSales = 0.0;
      double totalRevenue = 0.0;
      double totalDiscount = 0.0;
      double totalTax = 0.0;

      final productCounts = <String, _ProductStat>{};
      final categoryMap = <String, Map<String, dynamic>>{};
      final salesByHour = <String, double>{};
      final ordersByHour = <String, int>{};
      final paymentMethods = <String, double>{};
      final orderTypes = <String, double>{};

      for (final o in completed) {
        final sub = AppConstants.parseDouble(o['subtotal']);
        final grand = AppConstants.parseDouble(o['grand_total']);
        final disc = AppConstants.parseDouble(o['discount_amount']);
        final tax = AppConstants.parseDouble(o['tax_amount']);
        final payMethod = o['payment_method']?.toString() ?? 'Cash';
        final oType = o['order_type']?.toString() ?? 'QuickSale';

        totalSales += sub;
        totalRevenue += grand;
        totalDiscount += disc;
        totalTax += tax;

        paymentMethods[payMethod] = (paymentMethods[payMethod] ?? 0.0) + grand;
        orderTypes[oType] = (orderTypes[oType] ?? 0.0) + grand;

        final createdAt = o['created_at']?.toString() ?? '';
        String hourStr = '12';
        if (createdAt.length >= 13 && createdAt.contains('T')) {
          hourStr = createdAt.split('T')[1].substring(0, 2);
        }
        salesByHour[hourStr] = (salesByHour[hourStr] ?? 0.0) + grand;
        ordersByHour[hourStr] = (ordersByHour[hourStr] ?? 0) + 1;

        final items = (o['items'] as List<dynamic>?) ?? [];
        for (final item in items) {
          if (item is Map) {
            final name = item['product_name']?.toString() ?? item['name']?.toString() ?? 'Product';
            final qty = AppConstants.parseInt(item['quantity'], 1);
            final itemTotal = item['total'] ?? item['subtotal'];
            final price = AppConstants.parseDouble(item['price']);
            final rev = itemTotal != null ? AppConstants.parseDouble(itemTotal) : (price * qty);
            final img = item['image_url']?.toString();
            final catName = item['category_name']?.toString() ?? 'General';
            final catId = AppConstants.parseInt(item['category_id']);

            final existingP = productCounts[name];
            if (existingP == null) {
              productCounts[name] = _ProductStat(name: name, quantity: qty, revenue: rev, imageUrl: img);
            } else {
              existingP.quantity += qty;
              existingP.revenue += rev;
              if (img != null && img.isNotEmpty) existingP.imageUrl = img;
            }

            final curCat = categoryMap[catName];
            final curCatSales = curCat != null ? AppConstants.parseDouble(curCat['sales'] ?? curCat['sales_amount'] ?? curCat['revenue']) : 0.0;
            categoryMap[catName] = {
              'category_name': catName,
              'category_id': curCat?['category_id'] ?? catId,
              'sales': curCatSales + rev,
              'sales_amount': curCatSales + rev,
              'revenue': curCatSales + rev,
              'total_sales_value': curCatSales + rev,
              'orders': (curCat?['orders'] as int? ?? 0) + 1,
              'orders_count': (curCat?['orders_count'] as int? ?? 0) + 1,
              'order_count': (curCat?['order_count'] as int? ?? 0) + 1,
              'units_sold': (curCat?['units_sold'] as int? ?? 0) + qty,
              'total_units_sold': (curCat?['total_units_sold'] as int? ?? 0) + qty,
              'color': curCat?['color'] ?? '#FF5722',
            };
          }
        }
      }

      final netSales = totalSales - totalDiscount;
      final avgOrderValue = completed.isNotEmpty ? (totalRevenue / completed.length) : 0.0;
      final discountRate = totalSales > 0 ? (totalDiscount / totalSales * 100) : 0.0;
      final taxRate = netSales > 0 ? (totalTax / netSales * 100) : 0.0;

      final sortedProds = productCounts.values.toList()
        ..sort((a, b) => b.quantity.compareTo(a.quantity));
      final topProductsList = sortedProds.map((p) => {
        'name': p.name,
        'units_sold': p.quantity,
        'revenue': p.revenue,
        'image_url': p.imageUrl ?? '',
      }).toList();

      categoryMap.forEach((k, v) {
        final catSales = AppConstants.parseDouble(v['sales']);
        v['share'] = totalSales > 0 ? ((catSales / totalSales) * 100) : 0.0;
      });

      final recentOrders = completed.reversed.take(20).map((o) => {
        'id': o['id'] ?? o['order_id'],
        'order_number': o['order_number'] ?? 'QS-${o['id']}',
        'customer_name': o['customer_name'] ?? 'Walk-in Customer',
        'order_type': o['order_type'] ?? 'QuickSale',
        'grand_total': AppConstants.parseDouble(o['grand_total']),
        'payment_method': o['payment_method'] ?? 'Cash',
        'order_status': o['order_status'] ?? 'Completed',
        'created_at': o['created_at'] ?? '',
        'items_count': (o['items'] as List?)?.length ?? 0,
      }).toList();

      const dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
      const monthNames = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      final targetDt = DateTime.tryParse(targetDate) ?? DateTime.now();
      final rollingTrend = <Map<String, dynamic>>[];
      for (int i = 6; i >= 0; i--) {
        final dt = targetDt.subtract(Duration(days: i));
        final dStr =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        final dayList = orders.where((o) =>
            o['order_status']?.toString() == 'Completed' &&
            _dateOf(o['created_at']) == dStr);
        double rRev = 0;
        double rSales = 0;
        for (final o in dayList) {
          rRev += AppConstants.parseDouble(o['grand_total']);
          rSales += AppConstants.parseDouble(o['subtotal']);
        }
        rollingTrend.add({
          'label': dayNames[dt.weekday % 7],
          'sub_label': '${monthNames[dt.month - 1]} ${dt.day}',
          'start_date': dStr,
          'end_date': dStr,
          'orders': dayList.length,
          'revenue': rRev,
          'sales': rSales,
        });
      }

      return {
        'date': targetDate,
        'total_sales': totalSales,
        'totalSales': totalSales,
        'total_revenue': totalRevenue,
        'totalRevenue': totalRevenue,
        'total_orders': dayOrders.length,
        'totalOrders': dayOrders.length,
        'completed_orders': completed.length,
        'completedOrders': completed.length,
        'total_discount': totalDiscount,
        'totalDiscount': totalDiscount,
        'total_tax': totalTax,
        'totalTax': totalTax,
        'net_sales': netSales,
        'netSales': netSales,
        'avg_order_value': avgOrderValue,
        'avgOrderValue': avgOrderValue,
        'discount_rate': discountRate,
        'discountRate': discountRate,
        'tax_rate': taxRate,
        'taxRate': taxRate,
        'top_products': topProductsList,
        'category_sales': categoryMap,
        'sales_by_hour': salesByHour,
        'orders_by_hour': ordersByHour,
        'payment_methods': paymentMethods,
        'order_types': orderTypes,
        'recent_orders': recentOrders,
        'sales_trend': rollingTrend,
      };
    } catch (_) {
      return null;
    }
  }

  /// Revenue series for the chart.
  ///
  /// [mode] is `daily` (one point per day) or `weekly` (one point per week).
  Future<List<SalesTrendPoint>> getSalesTrend({
    String mode = 'daily',
    int points = 7,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getSalesTrendFirebase(mode: mode, points: points);
    }

    final body = await _get('/api/dashboard/sales-trend', {
      'mode': mode,
      'points': '$points',
    });

    return (body['series'] as List<dynamic>? ?? [])
        .map((e) => SalesTrendPoint.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<SalesTrendPoint>> _getSalesTrendFirebase({
    String mode = 'daily',
    int points = 7,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      const dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
      const monthNames = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];

      // Fast-path: Check today's pre-aggregated daily summary for rolling 7-day trend
      if (mode == 'daily' && points == 7) {
        final todayStr =
            '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final prevDt = now.subtract(const Duration(days: 1));
        final prevDate =
            '${prevDt.year.toString().padLeft(4, '0')}-${prevDt.month.toString().padLeft(2, '0')}-${prevDt.day.toString().padLeft(2, '0')}';
        final pair = await _getDailySummaryPair(
          businessId: businessId,
          targetDate: todayStr,
          prevDate: prevDate,
        );
        final trendRaw = pair[0]?['sales_trend'];
        if (trendRaw is List && trendRaw.isNotEmpty) {
          final list = <SalesTrendPoint>[];
          for (final t in trendRaw) {
            if (t is Map) {
              list.add(SalesTrendPoint.fromJson(Map<String, dynamic>.from(t)));
            }
          }
          if (list.isNotEmpty) return list;
        }
      }

      final firestore = PosFirebaseService.instance.firestore;
      final summariesRef = firestore
          .collection('businesses')
          .doc(businessId)
          .collection('daily_summaries');

      final oldestDt = mode == 'weekly'
          ? now.subtract(Duration(days: points * 7))
          : now.subtract(Duration(days: points));
      final oldestStr =
          '${oldestDt.year.toString().padLeft(4, '0')}-${oldestDt.month.toString().padLeft(2, '0')}-${oldestDt.day.toString().padLeft(2, '0')}';

      final snaps = await summariesRef
          .where(FieldPath.documentId, isGreaterThanOrEqualTo: oldestStr)
          .get();

      final summaryMap = <String, Map<String, dynamic>>{};
      for (final doc in snaps.docs) {
        summaryMap[doc.id] = doc.data();
      }

      if (summaryMap.isEmpty) {
        return _getSalesTrendFallbackFromOrders(businessId, mode, points);
      }

      final result = <SalesTrendPoint>[];

      if (mode == 'weekly') {
        for (int i = points - 1; i >= 0; i--) {
          final end = now.subtract(Duration(days: i * 7));
          final start = end.subtract(const Duration(days: 6));
          final startStr =
              '${start.year.toString().padLeft(4, '0')}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}';
          final endStr =
              '${end.year.toString().padLeft(4, '0')}-${end.month.toString().padLeft(2, '0')}-${end.day.toString().padLeft(2, '0')}';

          double rev = 0;
          double sales = 0;
          int orderCount = 0;

          for (final entry in summaryMap.entries) {
            if (entry.key.compareTo(startStr) >= 0 && entry.key.compareTo(endStr) <= 0) {
              rev += AppConstants.parseDouble(entry.value['total_revenue'] ?? entry.value['totalRevenue']);
              sales += AppConstants.parseDouble(entry.value['total_sales'] ?? entry.value['totalSales']);
              orderCount += AppConstants.parseInt(entry.value['total_orders'] ?? entry.value['totalOrders']);
            }
          }

          result.add(SalesTrendPoint(
            label: 'Wk ${points - i}',
            subLabel: '${monthNames[start.month - 1]} ${start.day}',
            startDate: startStr,
            endDate: endStr,
            orders: orderCount,
            revenue: rev,
            sales: sales,
          ));
        }
      } else {
        for (int i = points - 1; i >= 0; i--) {
          final dt = now.subtract(Duration(days: i));
          final dateStr =
              '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

          final s = summaryMap[dateStr];
          final rev = s != null ? AppConstants.parseDouble(s['total_revenue'] ?? s['totalRevenue']) : 0.0;
          final sales = s != null ? AppConstants.parseDouble(s['total_sales'] ?? s['totalSales']) : 0.0;
          final orderCount = s != null ? AppConstants.parseInt(s['total_orders'] ?? s['totalOrders']) : 0;

          result.add(SalesTrendPoint(
            label: dayNames[dt.weekday % 7],
            subLabel: '${monthNames[dt.month - 1]} ${dt.day}',
            startDate: dateStr,
            endDate: dateStr,
            orders: orderCount,
            revenue: rev,
            sales: sales,
          ));
        }
      }

      return result;
    } catch (e) {
      throw DashboardException('Error computing sales trend: $e');
    }
  }

  Future<List<SalesTrendPoint>> _getSalesTrendFallbackFromOrders(
    String businessId,
    String mode,
    int points,
  ) async {
    final orders = await _fetchFirebaseOrders(businessId);
    final completed =
        orders.where((o) => o['order_status']?.toString() == 'Completed').toList();

    const dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    const monthNames = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];

    final now = DateTime.now();
    final result = <SalesTrendPoint>[];

    if (mode == 'weekly') {
      for (int i = points - 1; i >= 0; i--) {
        final end = now.subtract(Duration(days: i * 7));
        final start = end.subtract(const Duration(days: 6));
        final startStr =
            '${start.year.toString().padLeft(4, '0')}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}';
        final endStr =
            '${end.year.toString().padLeft(4, '0')}-${end.month.toString().padLeft(2, '0')}-${end.day.toString().padLeft(2, '0')}';

        final weekOrders = completed.where((o) {
          final d = _dateOf(o['created_at']);
          return d.compareTo(startStr) >= 0 && d.compareTo(endStr) <= 0;
        }).toList();

        double rev = 0;
        double sales = 0;
        for (final o in weekOrders) {
          rev += AppConstants.parseDouble(o['grand_total']);
          sales += AppConstants.parseDouble(o['subtotal']);
        }

        result.add(SalesTrendPoint(
          label: 'Wk ${points - i}',
          subLabel: '${monthNames[start.month - 1]} ${start.day}',
          startDate: startStr,
          endDate: endStr,
          orders: weekOrders.length,
          revenue: rev,
          sales: sales,
        ));
      }
    } else {
      for (int i = points - 1; i >= 0; i--) {
        final dt = now.subtract(Duration(days: i));
        final dateStr =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

        final dayOrders = completed.where((o) => _dateOf(o['created_at']) == dateStr).toList();

        double rev = 0;
        double sales = 0;
        for (final o in dayOrders) {
          rev += AppConstants.parseDouble(o['grand_total']);
          sales += AppConstants.parseDouble(o['subtotal']);
        }

        result.add(SalesTrendPoint(
          label: dayNames[dt.weekday % 7],
          subLabel: '${monthNames[dt.month - 1]} ${dt.day}',
          startDate: dateStr,
          endDate: dateStr,
          orders: dayOrders.length,
          revenue: rev,
          sales: sales,
        ));
      }
    }

    return result;
  }

  /// Best sellers by units sold.
  ///
  /// [period] is `today`, `week`, `month` or `all`.
  Future<List<TopProduct>> getTopProducts({
    int limit = 5,
    String period = 'today',
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getTopProductsFirebase(limit: limit, period: period);
    }

    final body = await _get('/api/dashboard/top-products', {
      'limit': '$limit',
      'period': period,
    });

    return (body['products'] as List<dynamic>? ?? [])
        .map((e) => TopProduct.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<TopProduct>> _getTopProductsFirebase({
    int limit = 5,
    String period = 'today',
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

      final firestore = PosFirebaseService.instance.firestore;
      final summariesRef = firestore
          .collection('businesses')
          .doc(businessId)
          .collection('daily_summaries');

      if (period == 'today') {
        final prevDt = now.subtract(const Duration(days: 1));
        final prevDate =
            '${prevDt.year.toString().padLeft(4, '0')}-${prevDt.month.toString().padLeft(2, '0')}-${prevDt.day.toString().padLeft(2, '0')}';
        final pair = await _getDailySummaryPair(
          businessId: businessId,
          targetDate: todayStr,
          prevDate: prevDate,
        );
        final data = pair[0];
        if (data != null) {
          final topRaw = data['top_products'];
          if (topRaw is List && topRaw.isNotEmpty) {
            final list = <TopProduct>[];
            int rank = 1;
            for (final p in topRaw.take(limit)) {
              if (p is Map) {
                list.add(TopProduct(
                  rank: rank++,
                  name: p['name']?.toString() ?? p['product_name']?.toString() ?? 'Product',
                  quantity: AppConstants.parseInt(p['units_sold'] ?? p['unitsSold']),
                  revenue: AppConstants.parseDouble(p['revenue']),
                  growth: 0.0,
                  imageUrl: p['image_url']?.toString() ?? p['imageUrl']?.toString(),
                ));
              }
            }
            return list;
          }
        }
      } else {
        final days = period == 'week' ? 7 : (period == 'month' ? 30 : 90);
        final startDt = now.subtract(Duration(days: days));
        final startStr =
            '${startDt.year.toString().padLeft(4, '0')}-${startDt.month.toString().padLeft(2, '0')}-${startDt.day.toString().padLeft(2, '0')}';

        final snaps = await summariesRef
            .where(FieldPath.documentId, isGreaterThanOrEqualTo: startStr)
            .get();

        if (snaps.docs.isNotEmpty) {
          final productMap = <String, _ProductStat>{};
          for (final doc in snaps.docs) {
            final topRaw = doc.data()['top_products'];
            if (topRaw is List) {
              for (final p in topRaw) {
                if (p is Map) {
                  final name = p['name']?.toString() ?? 'Product';
                  final qty = AppConstants.parseInt(p['units_sold'] ?? p['unitsSold']);
                  final rev = AppConstants.parseDouble(p['revenue']);
                  final img = p['image_url']?.toString();
                  if (productMap.containsKey(name)) {
                    final existing = productMap[name]!;
                    existing.quantity += qty;
                    existing.revenue += rev;
                  } else {
                    productMap[name] = _ProductStat(
                      name: name,
                      quantity: qty,
                      revenue: rev,
                      imageUrl: img,
                    );
                  }
                }
              }
            }
          }

          if (productMap.isNotEmpty) {
            final sorted = productMap.values.toList()
              ..sort((a, b) => b.quantity.compareTo(a.quantity));
            int rank = 1;
            return sorted.take(limit).map((p) => TopProduct(
              rank: rank++,
              name: p.name,
              quantity: p.quantity,
              revenue: p.revenue,
              growth: 0.0,
              imageUrl: p.imageUrl,
            )).toList();
          }
        }
      }

      // Fallback to orders
      return _getTopProductsFallbackFromOrders(businessId, limit, period);
    } catch (e) {
      throw DashboardException('Error fetching top products: $e');
    }
  }

  Future<List<TopProduct>> _getTopProductsFallbackFromOrders(
    String businessId,
    int limit,
    String period,
  ) async {
    final orders = await _fetchFirebaseOrders(businessId);
    final now = DateTime.now();
    String? startFilter;
    if (period == 'today') {
      startFilter =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    } else if (period == 'week') {
      final w = now.subtract(const Duration(days: 6));
      startFilter =
          '${w.year.toString().padLeft(4, '0')}-${w.month.toString().padLeft(2, '0')}-${w.day.toString().padLeft(2, '0')}';
    } else if (period == 'month') {
      final m = now.subtract(const Duration(days: 29));
      startFilter =
          '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}-${m.day.toString().padLeft(2, '0')}';
    }

    final completed = orders.where((o) {
      if (o['order_status']?.toString() != 'Completed') return false;
      if (startFilter != null) {
        final d = _dateOf(o['created_at']);
        return d.compareTo(startFilter) >= 0;
      }
      return true;
    }).toList();

    final productMap = <String, _ProductStat>{};
    for (final o in completed) {
      final items = (o['items'] as List<dynamic>?) ?? [];
      for (final it in items) {
        if (it is Map) {
          final name =
              it['product_name']?.toString() ?? it['name']?.toString() ?? 'Product';
          final qty = AppConstants.parseInt(it['quantity'], 1);
          final rev = AppConstants.parseDouble(it['total'] ?? it['price']) * qty;
          final img = it['image_url']?.toString();
          final existing = productMap[name];
          if (existing == null) {
            productMap[name] = _ProductStat(
              name: name,
              quantity: qty,
              revenue: rev,
              imageUrl: img,
            );
          } else {
            existing.quantity += qty;
            existing.revenue += rev;
            if (img != null && img.isNotEmpty) existing.imageUrl = img;
          }
        }
      }
    }

    final sorted = productMap.values.toList()
      ..sort((a, b) => b.quantity.compareTo(a.quantity));
    final takeCount = sorted.length > limit ? limit : sorted.length;

    final result = <TopProduct>[];
    for (int i = 0; i < takeCount; i++) {
      final p = sorted[i];
      result.add(TopProduct(
        rank: i + 1,
        name: p.name,
        imageUrl: p.imageUrl,
        quantity: p.quantity,
        revenue: p.revenue,
        growth: 0.0,
      ));
    }
    return result;
  }

  /// One server-side page of recent orders, newest first.
  Future<RecentOrdersPage> getRecentOrders({
    int page = 1,
    int limit = 10,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getRecentOrdersFirebase(page: page, limit: limit);
    }

    final body = await _get('/api/dashboard/recent-orders', {
      'page': '$page',
      'limit': '$limit',
    });

    return RecentOrdersPage(
      orders: (body['orders'] as List<dynamic>? ?? [])
          .map((e) => RecentOrder.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      pagination: PaginationMeta.fromJson(
        (body['pagination'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }

  Future<RecentOrdersPage> _getRecentOrdersFirebase({
    int page = 1,
    int limit = 10,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final prevDt = now.subtract(const Duration(days: 1));
      final prevDate =
          '${prevDt.year.toString().padLeft(4, '0')}-${prevDt.month.toString().padLeft(2, '0')}-${prevDt.day.toString().padLeft(2, '0')}';

      // Fast-path: Check today's pre-aggregated summary for recent orders list
      if (page == 1) {
        final pair = await _getDailySummaryPair(
          businessId: businessId,
          targetDate: todayStr,
          prevDate: prevDate,
        );
        final recentRaw = pair[0]?['recent_orders'];
        if (recentRaw is List && recentRaw.isNotEmpty) {
          final list = <RecentOrder>[];
          for (final o in recentRaw.take(limit)) {
            if (o is Map) {
              list.add(RecentOrder.fromJson(Map<String, dynamic>.from(o)));
            }
          }
          final total = recentRaw.length;
          final totalPages = limit > 0 ? (total / limit).ceil() : 1;
          return RecentOrdersPage(
            orders: list,
            pagination: PaginationMeta(
              total: total,
              page: 1,
              limit: limit,
              totalPages: totalPages,
            ),
          );
        }
      }

      final orders = await _fetchFirebaseOrders(businessId);

      orders.sort((a, b) {
        final aCreated = a['created_at']?.toString() ?? '';
        final bCreated = b['created_at']?.toString() ?? '';
        return bCreated.compareTo(aCreated);
      });

      final total = orders.length;
      final totalPages = limit > 0 ? (total / limit).ceil() : 1;

      List<Map<String, dynamic>> pagedOrders = orders;
      if (limit > 0) {
        final startIndex = (page - 1) * limit;
        if (startIndex >= total) {
          pagedOrders = [];
        } else {
          final endIndex = (startIndex + limit) > total ? total : (startIndex + limit);
          pagedOrders = orders.sublist(startIndex, endIndex);
        }
      }

      final recent = pagedOrders.map((o) => RecentOrder.fromJson(o)).toList();
      final pagination = PaginationMeta(
        total: total,
        page: page,
        limit: limit,
        totalPages: totalPages,
      );

      return RecentOrdersPage(orders: recent, pagination: pagination);
    } catch (e) {
      throw DashboardException('Error fetching recent orders: $e');
    }
  }

  /// Category-wise sales contribution for [date] (defaults to today on the server).
  Future<CategorySalesData> getCategorySales({String? date}) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getCategorySalesFirebase(date: date);
    }

    final body = await _get('/api/dashboard/category-sales', {
      if (date != null && date.isNotEmpty) 'date': date,
    });

    return CategorySalesData.fromJson(body);
  }

  Future<CategorySalesData> _getCategorySalesFirebase({String? date}) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final targetDate = (date != null && date.isNotEmpty) ? date : todayStr;

      const defaultColors = [
        Color(0xFF10B981),
        Color(0xFF3B82F6),
        Color(0xFF8B5CF6),
        Color(0xFFF59E0B),
        Color(0xFF06B6D4),
        Color(0xFFEC4899),
        Color(0xFF6366F1),
        Color(0xFF14B8A6),
        Color(0xFFF97316),
      ];

      Map<String, dynamic>? data;
      if (targetDate == todayStr) {
        final parsed = DateTime.tryParse(targetDate) ?? now;
        final prevDt = parsed.subtract(const Duration(days: 1));
        final prevDate =
            '${prevDt.year.toString().padLeft(4, '0')}-${prevDt.month.toString().padLeft(2, '0')}-${prevDt.day.toString().padLeft(2, '0')}';
        final pair = await _getDailySummaryPair(
          businessId: businessId,
          targetDate: targetDate,
          prevDate: prevDate,
        );
        data = pair[0];
      } else {
        final firestore = PosFirebaseService.instance.firestore;
        final summaryDoc = await firestore
            .collection('businesses')
            .doc(businessId)
            .collection('daily_summaries')
            .doc(targetDate)
            .get();
        if (summaryDoc.exists) {
          data = summaryDoc.data();
        }
      }

      if (data != null) {
        final catRaw = data['category_sales'];
        if (catRaw is Map && catRaw.isNotEmpty) {
          final totalSales = AppConstants.parseDouble(
              data['total_sales'] ?? data['total_revenue']);
          final categories = <CategorySalesShare>[];
          final catList = catRaw.values.toList();
          catList.sort((a, b) {
            final aRev = AppConstants.parseDouble(
                (a as Map)['sales_amount'] ?? a['sales'] ?? a['revenue'] ?? a['total'] ?? a['total_sales_value']);
            final bRev = AppConstants.parseDouble(
                (b as Map)['sales_amount'] ?? b['sales'] ?? b['revenue'] ?? b['total'] ?? b['total_sales_value']);
            return bRev.compareTo(aRev);
          });

          double calculatedTotal = 0.0;
          for (int i = 0; i < catList.length; i++) {
            final c = catList[i] as Map;
            final salesAmt = AppConstants.parseDouble(
                c['sales_amount'] ?? c['sales'] ?? c['revenue'] ?? c['total'] ?? c['total_sales_value']);
            calculatedTotal += salesAmt;
          }
          final effectiveTotal = totalSales > 0 ? totalSales : calculatedTotal;

          for (int i = 0; i < catList.length; i++) {
            final c = catList[i] as Map;
            final salesAmt = AppConstants.parseDouble(
                c['sales_amount'] ?? c['sales'] ?? c['revenue'] ?? c['total'] ?? c['total_sales_value']);
            final pct = effectiveTotal > 0 ? (salesAmt / effectiveTotal * 100) : 0.0;
            categories.add(CategorySalesShare(
              categoryId: AppConstants.parseInt(c['category_id'] ?? c['id']),
              categoryName:
                  c['category_name']?.toString() ?? c['name']?.toString() ?? 'General',
              salesAmount: salesAmt,
              unitsSold: AppConstants.parseInt(c['units_sold'] ?? c['quantity'] ?? c['total_units_sold']),
              ordersCount: AppConstants.parseInt(c['orders_count'] ?? c['orders'] ?? c['order_count']),
              percentage: pct,
              color: defaultColors[i % defaultColors.length],
            ));
          }

          if (categories.isNotEmpty && (effectiveTotal > 0 || totalSales > 0)) {
            return CategorySalesData(
              date: targetDate,
              totalSales: effectiveTotal,
              categories: categories,
            );
          }
        }
      }

      // Fallback to orders
      return _getCategorySalesFallbackFromOrders(businessId, targetDate, defaultColors);
    } catch (e) {
      throw DashboardException('Error fetching category sales: $e');
    }
  }

  Future<CategorySalesData> _getCategorySalesFallbackFromOrders(
    String businessId,
    String targetDate,
    List<Color> defaultColors,
  ) async {
    final orders = await _fetchFirebaseOrders(businessId);
    final completed = orders.where((o) {
      final status = o['order_status']?.toString() ?? '';
      final isCompletedOrPaid = status == 'Completed' || status == 'KitchenIn' || o['payment_status']?.toString() == 'Paid';
      final notCancelled = status != 'Cancelled' && status != 'Canceled';
      return isCompletedOrPaid && notCancelled && _dateOf(o['created_at']) == targetDate;
    }).toList();

    // Preload product-to-category mapping to correct any orders where category was omitted
    final productCatMap = <String, Map<String, dynamic>>{};
    try {
      final firestore = PosFirebaseService.instance.firestore;
      final prodsSnapshot = await firestore
          .collection('businesses')
          .doc(businessId)
          .collection('products')
          .get();
      for (final pDoc in prodsSnapshot.docs) {
        final pData = pDoc.data();
        final pId = pData['id']?.toString() ?? pDoc.id;
        final pName = (pData['name'] ?? '').toString().trim().toLowerCase();
        final pCatId = pData['category_id'] ?? pData['categoryId'];
        final pCatName = pData['category_name'] ?? pData['categoryName'];
        if (pCatName != null && pCatName.toString().trim().isNotEmpty) {
          final info = {'category_id': pCatId, 'category_name': pCatName.toString().trim()};
          productCatMap[pId] = info;
          if (pName.isNotEmpty) {
            productCatMap['name:$pName'] = info;
          }
        }
      }
    } catch (_) {}

    final categoryMap = <String, _CategoryStat>{};
    double totalSales = 0;

    for (final o in completed) {
      final items = (o['items'] as List<dynamic>?) ?? [];
      final visitedInOrder = <String>{};

      for (final it in items) {
        if (it is Map) {
          var catName = it['category_name']?.toString()?.trim();
          var catId = AppConstants.parseInt(it['category_id']);

          if (catName == null || catName.isEmpty || catName == 'General' || catId == 0) {
            final prodId = it['product_id']?.toString() ?? it['id']?.toString();
            final rawName = (it['product_name'] ?? it['name'] ?? '')
                .toString()
                .split('\n')
                .first
                .trim()
                .toLowerCase();
            final match = (prodId != null ? productCatMap[prodId] : null) ?? productCatMap['name:$rawName'];
            if (match != null) {
              catName = match['category_name']?.toString();
              catId = AppConstants.parseInt(match['category_id']);
            }
          }

          catName = (catName != null && catName.isNotEmpty) ? catName : 'General';
          final qty = AppConstants.parseInt(it['quantity'], 1);
          final itemTotal = it['total'] ?? it['subtotal'];
          final price = AppConstants.parseDouble(it['price']);
          final lineTotal = itemTotal != null ? AppConstants.parseDouble(itemTotal) : (price * qty);

          totalSales += lineTotal;
          final existing = categoryMap[catName];
          if (existing == null) {
            categoryMap[catName] = _CategoryStat(
              categoryId: catId,
              categoryName: catName,
              salesAmount: lineTotal,
              unitsSold: qty,
              ordersCount: 1,
            );
          } else {
            existing.salesAmount += lineTotal;
            existing.unitsSold += qty;
            if (catId != 0 && existing.categoryId == 0) {
              existing.categoryId = catId;
            }
            if (!visitedInOrder.contains(catName)) {
              existing.ordersCount++;
            }
          }
          visitedInOrder.add(catName);
        }
      }
    }

    final categories = <CategorySalesShare>[];
    final sortedCats = categoryMap.values.toList()
      ..sort((a, b) => b.salesAmount.compareTo(a.salesAmount));

    for (int i = 0; i < sortedCats.length; i++) {
      final c = sortedCats[i];
      final pct = totalSales > 0 ? (c.salesAmount / totalSales * 100) : 0.0;
      categories.add(CategorySalesShare(
        categoryId: c.categoryId,
        categoryName: c.categoryName,
        salesAmount: c.salesAmount,
        unitsSold: c.unitsSold,
        ordersCount: c.ordersCount,
        percentage: pct,
        color: defaultColors[i % defaultColors.length],
      ));
    }

    return CategorySalesData(
      date: targetDate,
      totalSales: totalSales,
      categories: categories,
    );
  }
}

class _ProductStat {
  final String name;
  int quantity;
  double revenue;
  String? imageUrl;

  _ProductStat({
    required this.name,
    required this.quantity,
    required this.revenue,
    this.imageUrl,
  });
}

class _CategoryStat {
  int categoryId;
  final String categoryName;
  double salesAmount;
  int unitsSold;
  int ordersCount;

  _CategoryStat({
    required this.categoryId,
    required this.categoryName,
    required this.salesAmount,
    required this.unitsSold,
    required this.ordersCount,
  });
}
