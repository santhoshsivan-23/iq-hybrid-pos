import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:path/path.dart' as p;
import '../constants/app_constants.dart';
import 'auth_service.dart';
import 'firebase_service.dart';
import 'order_pdf_service.dart';
import 'order_service.dart';

class AnalyticsService {
  AnalyticsService._();
  static final AnalyticsService instance = AnalyticsService._();

  static const Duration _timeout = Duration(seconds: 15);

  /// HTTP client used for legacy API calls. Swappable for unit tests.
  @visibleForTesting
  http.Client client = http.Client();

  /// In-memory cache of generated report PDF bytes for Firebase mode.
  final Map<String, Uint8List> _reportJobCache = {};
  final Map<String, Map<String, dynamic>> _reportJobMeta = {};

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

  static List<Map<String, String>> _generateDateList(String start, String end) {
    final list = <Map<String, String>>[];
    final now = DateTime.now();
    var cur = DateTime.tryParse(start) ?? now;
    final endDate = DateTime.tryParse(end) ?? now;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];

    while (!cur.isAfter(endDate)) {
      final y = cur.year.toString().padLeft(4, '0');
      final m = cur.month.toString().padLeft(2, '0');
      final d = cur.day.toString().padLeft(2, '0');
      final dStr = '$y-$m-$d';
      final formatted = '${months[cur.month - 1]} ${cur.day}';
      list.add({
        'date': dStr,
        'formatted_date': formatted,
      });
      cur = cur.add(const Duration(days: 1));
    }
    return list;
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

  /// Fetch analytics data for given date range.
  /// [startDate] format: YYYY-MM-DD
  /// [endDate] format: YYYY-MM-DD
  Future<Map<String, dynamic>> getAnalytics({
    String? startDate,
    String? endDate,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getAnalyticsFirebase(startDate: startDate, endDate: endDate);
    }
    return _getAnalyticsHttp(startDate: startDate, endDate: endDate);
  }

  Future<Map<String, dynamic>> _getAnalyticsFirebase({
    String? startDate,
    String? endDate,
  }) async {
    try {
      final businessId = await _resolveBusinessId();
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final end = (endDate != null && endDate.isNotEmpty) ? endDate : todayStr;
      final start = (startDate != null && startDate.isNotEmpty)
          ? startDate
          : '${now.subtract(const Duration(days: 6)).year.toString().padLeft(4, '0')}-${now.subtract(const Duration(days: 6)).month.toString().padLeft(2, '0')}-${now.subtract(const Duration(days: 6)).day.toString().padLeft(2, '0')}';

      final firestore = PosFirebaseService.instance.firestore;
      final summariesRef = firestore
          .collection('businesses')
          .doc(businessId)
          .collection('daily_summaries');

      // ── PRE-AGGREGATION QUERY (< 50ms) ──
      final snaps = await summariesRef
          .where(FieldPath.documentId, isGreaterThanOrEqualTo: start)
          .where(FieldPath.documentId, isLessThanOrEqualTo: end)
          .get();

      if (snaps.docs.isNotEmpty) {
        return _buildAnalyticsFromSummaries(businessId, start, end, snaps.docs);
      }

      // Fallback to orders (with server-side aggregation when possible)
      return _getAnalyticsFallbackFromOrders(businessId, start, end);
    } catch (e) {
      return {
        'success': false,
        'message': 'Error calculating analytics from Firebase: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _buildAnalyticsFromSummaries(
    String businessId,
    String start,
    String end,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) async {
    final now = DateTime.now();
    final pStart = DateTime.tryParse(start) ?? now;
    final pEnd = DateTime.tryParse(end) ?? now;

    int totalOrders = 0;
    int completedOrders = 0;
    int pendingOrders = 0;
    int cancelledOrders = 0;

    double totalSales = 0.0;
    double totalDiscount = 0.0;
    double totalTax = 0.0;
    double totalRevenue = 0.0;

    final paymentCounts = <String, double>{};
    final paymentOrderCounts = <String, int>{};
    final orderTypeCounts = <String, double>{};
    final orderTypeOrderCounts = <String, int>{};

    final productAgg = <String, Map<String, dynamic>>{};
    final categoryAgg = <String, Map<String, dynamic>>{};
    final summaryByDate = <String, Map<String, dynamic>>{};

    for (final doc in docs) {
      final d = doc.data();
      summaryByDate[doc.id] = d;

      final tOrders = AppConstants.parseInt(d['total_orders'] ?? d['totalOrders']);
      final cOrders = AppConstants.parseInt(d['completed_orders'] ?? d['completedOrders']);
      final canOrders = AppConstants.parseInt(d['cancelled_orders'] ?? d['cancelledOrders']);
      final pOrders = AppConstants.parseInt(d['pending_orders'] ?? d['pendingOrders']);

      totalOrders += tOrders;
      completedOrders += cOrders;
      cancelledOrders += canOrders;
      pendingOrders += pOrders;

      final s = AppConstants.parseDouble(d['total_sales'] ?? d['totalSales']);
      final disc = AppConstants.parseDouble(d['total_discount'] ?? d['totalDiscount']);
      final tx = AppConstants.parseDouble(d['total_tax'] ?? d['totalTax']);
      final r = AppConstants.parseDouble(d['total_revenue'] ?? d['totalRevenue']);

      totalSales += s;
      totalDiscount += disc;
      totalTax += tx;
      totalRevenue += r;

      final payRaw = d['payment_methods'];
      if (payRaw is Map) {
        payRaw.forEach((k, v) {
          final method = k.toString();
          final amt = v is Map
              ? AppConstants.parseDouble(v['amount'] ?? v['total_amount'] ?? v['revenue'])
              : AppConstants.parseDouble(v);
          final cnt = v is Map
              ? AppConstants.parseInt(v['count'] ?? v['transaction_count'] ?? v['order_count'], 1)
              : 1;
          paymentCounts[method] = (paymentCounts[method] ?? 0.0) + amt;
          paymentOrderCounts[method] = (paymentOrderCounts[method] ?? 0) + cnt;
        });
      }

      final typeRaw = d['order_types'];
      if (typeRaw is Map) {
        typeRaw.forEach((k, v) {
          final t = k.toString();
          final amt = v is Map
              ? AppConstants.parseDouble(v['amount'] ?? v['revenue'] ?? v['total_amount'])
              : AppConstants.parseDouble(v);
          final cnt = v is Map
              ? AppConstants.parseInt(v['count'] ?? v['order_count'] ?? v['transaction_count'], 1)
              : 1;
          orderTypeCounts[t] = (orderTypeCounts[t] ?? 0.0) + amt;
          orderTypeOrderCounts[t] = (orderTypeOrderCounts[t] ?? 0) + cnt;
        });
      }

      final prodsRaw = d['top_products'];
      if (prodsRaw is List) {
        for (final item in prodsRaw) {
          if (item is Map) {
            final pName = item['product_name']?.toString() ?? item['name']?.toString() ?? 'Product';
            final pId = AppConstants.parseInt(item['product_id'] ?? item['id']);
            final cName = item['category_name']?.toString() ?? item['category']?.toString() ?? 'General';
            final qty = AppConstants.parseInt(item['units_sold'] ?? item['unitsSold'] ?? item['quantity'], 1);
            final rev = AppConstants.parseDouble(item['revenue'] ?? item['total']);

            final existingP = productAgg[pName];
            if (existingP == null) {
              productAgg[pName] = {
                'product_id': pId,
                'product_name': pName,
                'category_name': cName,
                'units_sold': qty,
                'revenue': rev,
                'orders_count': 1,
              };
            } else {
              existingP['units_sold'] = (existingP['units_sold'] as int) + qty;
              existingP['revenue'] = (existingP['revenue'] as double) + rev;
              existingP['orders_count'] = (existingP['orders_count'] as int) + 1;
            }
          }
        }
      }

      final catsRaw = d['category_sales'];
      if (catsRaw is Map) {
        catsRaw.forEach((k, v) {
          if (v is Map) {
            final cName = v['category_name']?.toString() ?? k.toString();
            final cId = AppConstants.parseInt(v['category_id'] ?? v['id']);
            final qty = AppConstants.parseInt(v['units_sold'] ?? v['unitsSold'] ?? v['quantity'] ?? v['orders']);
            final rev = AppConstants.parseDouble(v['sales'] ?? v['sales_amount'] ?? v['revenue']);
            final orders = AppConstants.parseInt(v['orders'] ?? v['orders_count'], 1);

            final existingC = categoryAgg[cName];
            if (existingC == null) {
              categoryAgg[cName] = {
                'category_id': cId,
                'category_name': cName,
                'units_sold': qty,
                'revenue': rev,
                'orders_count': orders,
              };
            } else {
              existingC['units_sold'] = (existingC['units_sold'] as int) + qty;
              existingC['revenue'] = (existingC['revenue'] as double) + rev;
              existingC['orders_count'] = (existingC['orders_count'] as int) + orders;
            }
          }
        });
      }
    }

    final netSales = totalSales - totalDiscount;
    final avgOrderValue = completedOrders > 0 ? (totalRevenue / completedOrders) : 0.0;
    final completionRate = totalOrders > 0 ? (completedOrders / totalOrders * 100) : 0.0;
    final cancellationRate = totalOrders > 0 ? (cancelledOrders / totalOrders * 100) : 0.0;

    final durationDays = pEnd.difference(pStart).inDays + 1;
    final prevStartDt = pStart.subtract(Duration(days: durationDays));
    final prevEndDt = pStart.subtract(const Duration(days: 1));
    final prevStartStr =
        '${prevStartDt.year.toString().padLeft(4, '0')}-${prevStartDt.month.toString().padLeft(2, '0')}-${prevStartDt.day.toString().padLeft(2, '0')}';
    final prevEndStr =
        '${prevEndDt.year.toString().padLeft(4, '0')}-${prevEndDt.month.toString().padLeft(2, '0')}-${prevEndDt.day.toString().padLeft(2, '0')}';

    double prevRevenue = 0.0;
    int prevOrders = 0;

    try {
      final prevSnaps = await PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(businessId)
          .collection('daily_summaries')
          .where(FieldPath.documentId, isGreaterThanOrEqualTo: prevStartStr)
          .where(FieldPath.documentId, isLessThanOrEqualTo: prevEndStr)
          .get();

      for (final doc in prevSnaps.docs) {
        prevRevenue += AppConstants.parseDouble(doc.data()['total_revenue'] ?? doc.data()['totalRevenue']);
        prevOrders += AppConstants.parseInt(doc.data()['total_orders'] ?? doc.data()['totalOrders']);
      }
    } catch (_) {}

    final ordersGrowth = prevOrders > 0 ? ((totalOrders - prevOrders) / prevOrders * 100) : 0.0;
    final revenueGrowth = prevRevenue > 0 ? ((totalRevenue - prevRevenue) / prevRevenue * 100) : 0.0;

    final dailyData = <Map<String, dynamic>>[];
    var cur = pStart;
    while (!cur.isAfter(pEnd)) {
      final dStr =
          '${cur.year.toString().padLeft(4, '0')}-${cur.month.toString().padLeft(2, '0')}-${cur.day.toString().padLeft(2, '0')}';
      final daySummary = summaryByDate[dStr];
      if (daySummary != null) {
        dailyData.add({
          'date': dStr,
          'revenue': AppConstants.parseDouble(daySummary['total_revenue'] ?? daySummary['totalRevenue']),
          'orders': AppConstants.parseInt(daySummary['total_orders'] ?? daySummary['totalOrders']),
          'sales': AppConstants.parseDouble(daySummary['total_sales'] ?? daySummary['totalSales']),
        });
      } else {
        dailyData.add({
          'date': dStr,
          'revenue': 0.0,
          'orders': 0,
          'sales': 0.0,
        });
      }
      cur = cur.add(const Duration(days: 1));
    }

    final paymentBreakdown = <String, dynamic>{};
    paymentCounts.forEach((method, amount) {
      final cnt = paymentOrderCounts[method] ?? 0;
      final pct = totalRevenue > 0 ? (amount / totalRevenue * 100) : 0.0;
      paymentBreakdown[method] = {
        'count': cnt,
        'order_count': cnt,
        'transaction_count': cnt,
        'amount': amount,
        'revenue': amount,
        'total_amount': amount,
        'total_revenue': amount,
        'percentage': pct,
      };
    });

    final orderTypeBreakdown = <String, dynamic>{};
    orderTypeCounts.forEach((type, amount) {
      final cnt = orderTypeOrderCounts[type] ?? 0;
      final pct = totalRevenue > 0 ? (amount / totalRevenue * 100) : 0.0;
      orderTypeBreakdown[type] = {
        'count': cnt,
        'order_count': cnt,
        'transaction_count': cnt,
        'amount': amount,
        'revenue': amount,
        'total_amount': amount,
        'total_revenue': amount,
        'percentage': pct,
      };
    });

    final enrichedProducts = productAgg.values.map((p) {
      final rev = AppConstants.parseDouble(p['revenue'] ?? p['total_sales_value'] ?? p['sales_amount']);
      final units = AppConstants.parseInt(p['units_sold'] ?? p['total_units_sold']);
      final pct = totalRevenue > 0 ? (rev / totalRevenue * 100) : 0.0;
      return {
        ...p,
        'total_units_sold': units,
        'units_sold': units,
        'quantity': units,
        'total_sales_value': rev,
        'sales_amount': rev,
        'total_sales': rev,
        'revenue': rev,
        'percentage': double.parse(pct.toStringAsFixed(1)),
        'percentage_contribution': double.parse(pct.toStringAsFixed(1)),
        'sharePct': double.parse(pct.toStringAsFixed(1)),
      };
    }).toList();

    final enrichedCategories = categoryAgg.values.map((c) {
      final rev = AppConstants.parseDouble(c['revenue'] ?? c['total_sales_value'] ?? c['sales_amount']);
      final units = AppConstants.parseInt(c['units_sold'] ?? c['total_units_sold']);
      final pct = totalRevenue > 0 ? (rev / totalRevenue * 100) : 0.0;
      return {
        ...c,
        'total_units_sold': units,
        'units_sold': units,
        'quantity': units,
        'total_sales_value': rev,
        'sales_amount': rev,
        'total_sales': rev,
        'revenue': rev,
        'percentage': double.parse(pct.toStringAsFixed(1)),
        'percentage_contribution': double.parse(pct.toStringAsFixed(1)),
        'share': double.parse(pct.toStringAsFixed(1)),
        'sharePct': double.parse(pct.toStringAsFixed(1)),
      };
    }).toList();

    return {
      'success': true,
      'stats': {
        'total_orders': totalOrders,
        'completed_orders': completedOrders,
        'pending_orders': pendingOrders,
        'cancelled_orders': cancelledOrders,
        'completion_rate': completionRate,
        'cancellation_rate': cancellationRate,
        'orders_growth': ordersGrowth,
        'total_sales': totalSales,
        'total_discount': totalDiscount,
        'total_tax': totalTax,
        'net_sales': netSales,
        'total_revenue': totalRevenue,
        'revenue_growth': revenueGrowth,
        'avg_order_value': avgOrderValue,
      },
      'daily_data': dailyData,
      'payment_breakdown': paymentBreakdown,
      'order_type_breakdown': orderTypeBreakdown,
      'product_analysis': enrichedProducts,
      'category_analysis': enrichedCategories,
    };
  }

  Future<Map<String, dynamic>> _getAnalyticsFallbackFromOrders(
    String businessId,
    String start,
    String end,
  ) async {
    final now = DateTime.now();
    final orders = await _fetchFirebaseOrders(businessId);

    // Filter within range
    final rangeOrders = orders.where((o) {
      final d = _dateOf(o['created_at'] ?? o['createdAt']);
      return d.compareTo(start) >= 0 && d.compareTo(end) <= 0;
    }).toList();

    final totalOrders = rangeOrders.length;
    final completed = rangeOrders.where((o) {
      final status = (o['order_status'] ?? o['orderStatus'] ?? o['status'])?.toString().trim().toLowerCase() ?? '';
      return status == 'completed';
    }).toList();
    final completedOrders = completed.length;
    final pendingOrders = rangeOrders.where((o) {
      final status = (o['order_status'] ?? o['orderStatus'] ?? o['status'])?.toString().trim().toLowerCase() ?? '';
      return status == 'pending' || status == 'kitchenin';
    }).length;
    final cancelledOrders = rangeOrders.where((o) {
      final status = (o['order_status'] ?? o['orderStatus'] ?? o['status'])?.toString().trim().toLowerCase() ?? '';
      return status == 'cancelled' || status == 'canceled';
    }).length;

    final completionRate =
        totalOrders > 0 ? (completedOrders / totalOrders * 100) : 0.0;
    final cancellationRate =
        totalOrders > 0 ? (cancelledOrders / totalOrders * 100) : 0.0;

    double totalSales = 0.0;
    double totalDiscount = 0.0;
    double totalTax = 0.0;
    double totalRevenue = 0.0;

    final paymentCounts = <String, double>{};
    final paymentOrderCounts = <String, int>{};
    final orderTypeCounts = <String, double>{};
    final orderTypeOrderCounts = <String, int>{};

    final productAgg = <String, Map<String, dynamic>>{};
    final categoryAgg = <String, Map<String, dynamic>>{};

    // Order type breakdown across all non-cancelled orders (matches backend logic)
    for (final o in rangeOrders) {
      final status = (o['order_status'] ?? o['orderStatus'] ?? o['status'])?.toString().trim().toLowerCase() ?? '';
      if (status == 'cancelled' || status == 'canceled') continue;
      final oType = o['order_type']?.toString() ?? 'QuickSale';
      final grand = AppConstants.parseDouble(o['grand_total'] ?? o['grandTotal']);
      orderTypeOrderCounts[oType] = (orderTypeOrderCounts[oType] ?? 0) + 1;
      if (status == 'completed' || (o['payment_status']?.toString().toLowerCase() == 'paid')) {
        orderTypeCounts[oType] = (orderTypeCounts[oType] ?? 0.0) + grand;
      }
    }

    for (final o in completed) {
      final sub = AppConstants.parseDouble(o['subtotal'] ?? o['subTotal']);
      final disc = AppConstants.parseDouble(o['discount_amount'] ?? o['discountAmount']);
      final tax = AppConstants.parseDouble(o['tax_amount'] ?? o['taxAmount']);
      final grand = AppConstants.parseDouble(o['grand_total'] ?? o['grandTotal']);

      totalSales += sub;
      totalDiscount += disc;
      totalTax += tax;
      totalRevenue += grand;

      // Payment breakdown
      final payMethod = o['payment_method']?.toString() ?? 'Cash';
      paymentCounts[payMethod] = (paymentCounts[payMethod] ?? 0.0) + grand;
      paymentOrderCounts[payMethod] = (paymentOrderCounts[payMethod] ?? 0) + 1;

      // Item aggregations
      final items = (o['items'] as List<dynamic>?) ?? [];
      for (final item in items) {
        if (item is Map) {
          final pName = item['product_name']?.toString() ??
              item['name']?.toString() ??
              'Product';
          final pId = AppConstants.parseInt(item['product_id'] ?? item['id']);
          final cName = item['category_name']?.toString() ?? item['category']?.toString() ?? 'General';
          final cId = AppConstants.parseInt(item['category_id']);
          final qty = AppConstants.parseInt(item['quantity'], 1);
          final price = AppConstants.parseDouble(item['price']);
          final rev = AppConstants.parseDouble(item['total'] ?? item['subtotal']) > 0
              ? AppConstants.parseDouble(item['total'] ?? item['subtotal'])
              : (price * qty);

          final existingP = productAgg[pName];
          if (existingP == null) {
            productAgg[pName] = {
              'product_id': pId,
              'product_name': pName,
              'category_name': cName,
              'units_sold': qty,
              'revenue': rev,
              'orders_count': 1,
            };
          } else {
            existingP['units_sold'] = (existingP['units_sold'] as int) + qty;
            existingP['revenue'] = (existingP['revenue'] as double) + rev;
            existingP['orders_count'] = (existingP['orders_count'] as int) + 1;
          }

          final existingC = categoryAgg[cName];
          if (existingC == null) {
            categoryAgg[cName] = {
              'category_id': cId,
              'category_name': cName,
              'units_sold': qty,
              'revenue': rev,
              'orders_count': 1,
            };
          } else {
            existingC['units_sold'] = (existingC['units_sold'] as int) + qty;
            existingC['revenue'] = (existingC['revenue'] as double) + rev;
            existingC['orders_count'] = (existingC['orders_count'] as int) + 1;
          }
        }
      }
    }

    final netSales = totalSales - totalDiscount;
    final avgOrderValue =
        completedOrders > 0 ? (totalRevenue / completedOrders) : 0.0;

    // Previous period comparison for growth
    final pStart = DateTime.tryParse(start) ?? now;
    final pEnd = DateTime.tryParse(end) ?? now;
    final durationDays = pEnd.difference(pStart).inDays + 1;
    final prevStartDt = pStart.subtract(Duration(days: durationDays));
    final prevEndDt = pStart.subtract(const Duration(days: 1));
    final prevStartStr =
        '${prevStartDt.year.toString().padLeft(4, '0')}-${prevStartDt.month.toString().padLeft(2, '0')}-${prevStartDt.day.toString().padLeft(2, '0')}';
    final prevEndStr =
        '${prevEndDt.year.toString().padLeft(4, '0')}-${prevEndDt.month.toString().padLeft(2, '0')}-${prevEndDt.day.toString().padLeft(2, '0')}';

    final prevOrders = orders.where((o) {
      final d = _dateOf(o['created_at'] ?? o['createdAt']);
      return d.compareTo(prevStartStr) >= 0 && d.compareTo(prevEndStr) <= 0;
    }).toList();

    final prevCompleted =
        prevOrders.where((o) => (o['order_status'] ?? o['orderStatus'] ?? o['status'])?.toString().trim().toLowerCase() == 'completed').toList();
    double prevRevenue = 0.0;
    for (final o in prevCompleted) {
      prevRevenue += AppConstants.parseDouble(o['grand_total'] ?? o['grandTotal']);
    }
    final ordersGrowth = prevOrders.isNotEmpty
        ? ((totalOrders - prevOrders.length) / prevOrders.length * 100)
        : 0.0;
    final revenueGrowth = prevRevenue > 0
        ? ((totalRevenue - prevRevenue) / prevRevenue * 100)
        : 0.0;

    // Daily data generation
    final dailyData = <Map<String, dynamic>>[];
    var cur = pStart;
    while (!cur.isAfter(pEnd)) {
      final dStr =
          '${cur.year.toString().padLeft(4, '0')}-${cur.month.toString().padLeft(2, '0')}-${cur.day.toString().padLeft(2, '0')}';
      final dayOrders =
          completed.where((o) => _dateOf(o['created_at'] ?? o['createdAt']) == dStr).toList();
      double dRev = 0.0;
      double dSales = 0.0;
      for (final o in dayOrders) {
        dRev += AppConstants.parseDouble(o['grand_total'] ?? o['grandTotal']);
        dSales += AppConstants.parseDouble(o['subtotal'] ?? o['subTotal']);
      }
      dailyData.add({
        'date': dStr,
        'revenue': dRev,
        'orders': dayOrders.length,
        'sales': dSales,
      });
      cur = cur.add(const Duration(days: 1));
    }

    final paymentBreakdown = <String, dynamic>{};
    paymentCounts.forEach((method, amount) {
      final cnt = paymentOrderCounts[method] ?? 0;
      final pct = totalRevenue > 0 ? (amount / totalRevenue * 100) : 0.0;
      paymentBreakdown[method] = {
        'count': cnt,
        'order_count': cnt,
        'transaction_count': cnt,
        'amount': amount,
        'revenue': amount,
        'total_amount': amount,
        'total_revenue': amount,
        'percentage': pct,
      };
    });

    final orderTypeBreakdown = <String, dynamic>{};
    orderTypeCounts.forEach((type, amount) {
      final cnt = orderTypeOrderCounts[type] ?? 0;
      final pct = totalRevenue > 0 ? (amount / totalRevenue * 100) : 0.0;
      orderTypeBreakdown[type] = {
        'count': cnt,
        'order_count': cnt,
        'transaction_count': cnt,
        'amount': amount,
        'revenue': amount,
        'total_amount': amount,
        'total_revenue': amount,
        'percentage': pct,
      };
    });

    final enrichedProducts = productAgg.values.map((p) {
      final rev = AppConstants.parseDouble(p['revenue'] ?? p['total_sales_value'] ?? p['sales_amount']);
      final units = AppConstants.parseInt(p['units_sold'] ?? p['total_units_sold']);
      final pct = totalRevenue > 0 ? (rev / totalRevenue * 100) : 0.0;
      return {
        ...p,
        'total_units_sold': units,
        'units_sold': units,
        'quantity': units,
        'total_sales_value': rev,
        'sales_amount': rev,
        'total_sales': rev,
        'revenue': rev,
        'percentage': double.parse(pct.toStringAsFixed(1)),
        'percentage_contribution': double.parse(pct.toStringAsFixed(1)),
        'sharePct': double.parse(pct.toStringAsFixed(1)),
      };
    }).toList();

    final enrichedCategories = categoryAgg.values.map((c) {
      final rev = AppConstants.parseDouble(c['revenue'] ?? c['total_sales_value'] ?? c['sales_amount']);
      final units = AppConstants.parseInt(c['units_sold'] ?? c['total_units_sold']);
      final pct = totalRevenue > 0 ? (rev / totalRevenue * 100) : 0.0;
      return {
        ...c,
        'total_units_sold': units,
        'units_sold': units,
        'quantity': units,
        'total_sales_value': rev,
        'sales_amount': rev,
        'total_sales': rev,
        'revenue': rev,
        'percentage': double.parse(pct.toStringAsFixed(1)),
        'percentage_contribution': double.parse(pct.toStringAsFixed(1)),
        'share': double.parse(pct.toStringAsFixed(1)),
        'sharePct': double.parse(pct.toStringAsFixed(1)),
      };
    }).toList();

    return {
      'success': true,
      'stats': {
        'total_orders': totalOrders,
        'completed_orders': completedOrders,
        'pending_orders': pendingOrders,
        'cancelled_orders': cancelledOrders,
        'completion_rate': completionRate,
        'cancellation_rate': cancellationRate,
        'orders_growth': ordersGrowth,
        'total_sales': totalSales,
        'total_discount': totalDiscount,
        'total_tax': totalTax,
        'net_sales': netSales,
        'total_revenue': totalRevenue,
        'revenue_growth': revenueGrowth,
        'avg_order_value': avgOrderValue,
      },
      'daily_data': dailyData,
      'payment_breakdown': paymentBreakdown,
      'order_type_breakdown': orderTypeBreakdown,
      'product_analysis': enrichedProducts,
      'category_analysis': enrichedCategories,
    };
  }

  Future<Map<String, dynamic>> _getAnalyticsHttp({
    String? startDate,
    String? endDate,
  }) async {
    try {
      final queryParams = <String>[];
      if (startDate != null && startDate.isNotEmpty) {
        queryParams.add('start_date=$startDate');
      }
      if (endDate != null && endDate.isNotEmpty) {
        queryParams.add('end_date=$endDate');
      }

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics$queryString');

      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        return {
          'success': false,
          'message': 'Server error: ${response.statusCode}',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error: $e',
      };
    }
  }

  /// Fetch product analysis data for given date range.
  Future<Map<String, dynamic>> getProductAnalysis({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getProductAnalysisFirebase(
        fromDate: fromDate,
        toDate: toDate,
        businessId: businessId,
      );
    }
    return _getProductAnalysisHttp(
      fromDate: fromDate,
      toDate: toDate,
      businessId: businessId,
    );
  }

  Future<Map<String, dynamic>> _getProductAnalysisFirebase({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final bId = businessId ?? await _resolveBusinessId();
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final end = (toDate != null && toDate.isNotEmpty) ? toDate : todayStr;
      final start = (fromDate != null && fromDate.isNotEmpty)
          ? fromDate
          : '${now.subtract(const Duration(days: 6)).year.toString().padLeft(4, '0')}-${now.subtract(const Duration(days: 6)).month.toString().padLeft(2, '0')}-${now.subtract(const Duration(days: 6)).day.toString().padLeft(2, '0')}';

      final firestore = PosFirebaseService.instance.firestore;

      // 1. Fetch catalog products to ensure category names, prices, and low-sales items are tracked
      final catalogMap = <String, Map<String, dynamic>>{};
      try {
        final catalogSnap = await firestore
            .collection('businesses')
            .doc(bId)
            .collection('products')
            .get();
        for (final doc in catalogSnap.docs) {
          final data = doc.data();
          final name = data['name']?.toString() ?? data['product_name']?.toString() ?? '';
          if (name.isNotEmpty) {
            catalogMap[name] = {
              'id': data['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 100000),
              'name': name,
              'category': data['category']?.toString() ?? data['category_name']?.toString() ?? 'General',
              'image_url': data['image_url']?.toString() ?? data['image']?.toString() ?? '',
              'price': AppConstants.parseDouble(data['price'] ?? data['selling_price']),
            };
          }
        }
      } catch (_) {}

      final productAgg = <String, Map<String, dynamic>>{};
      final dailyMap = <String, Map<String, double>>{};

      // 2. Try pre-aggregated daily summaries
      final summariesSnap = await firestore
          .collection('businesses')
          .doc(bId)
          .collection('daily_summaries')
          .where(FieldPath.documentId, isGreaterThanOrEqualTo: start)
          .where(FieldPath.documentId, isLessThanOrEqualTo: end)
          .get();

      if (summariesSnap.docs.isNotEmpty) {
        for (final doc in summariesSnap.docs) {
          final d = doc.id;
          final dData = doc.data();
          dailyMap.putIfAbsent(d, () => {
            'revenue': AppConstants.parseDouble(dData['total_revenue'] ?? dData['totalRevenue']),
            'units': AppConstants.parseDouble(dData['total_orders'] ?? dData['totalOrders']),
          });

          final topRaw = dData['top_products'];
          if (topRaw is List) {
            for (final it in topRaw) {
              if (it is Map) {
                final pName = it['product_name']?.toString() ?? it['name']?.toString() ?? 'Product';
                final catInfo = catalogMap[pName];
                final pId = AppConstants.parseInt(it['product_id'] ?? it['id'] ?? catInfo?['id']);
                final cName = it['category_name']?.toString() ?? it['category']?.toString() ?? catInfo?['category']?.toString() ?? 'General';
                final img = it['image_url']?.toString() ?? it['product_image']?.toString() ?? catInfo?['image_url']?.toString() ?? '';
                final qty = AppConstants.parseInt(it['units_sold'] ?? it['unitsSold'] ?? it['quantity'], 1);
                final rev = AppConstants.parseDouble(it['revenue'] ?? it['total']);
                final price = qty > 0 ? (rev / qty) : AppConstants.parseDouble(it['price'] ?? catInfo?['price']);

                final existing = productAgg[pName];
                if (existing == null) {
                  productAgg[pName] = {
                    'product_id': pId,
                    'product_name': pName,
                    'name': pName,
                    'category_name': cName,
                    'category': cName,
                    'image_url': img,
                    'product_image': img,
                    'units_sold': qty,
                    'revenue': rev,
                    'price': price,
                  };
                } else {
                  existing['units_sold'] = (existing['units_sold'] as int) + qty;
                  existing['revenue'] = (existing['revenue'] as double) + rev;
                  if (img.isNotEmpty) {
                    existing['image_url'] = img;
                    existing['product_image'] = img;
                  }
                }
              }
            }
          }
        }
      }

      // 3. Fallback to orders if summaries was empty or had no product sales
      if (productAgg.isEmpty) {
        final orders = await _fetchFirebaseOrders(bId);
        final validOrders = orders.where((o) {
          final status = (o['order_status'] ?? o['orderStatus'] ?? o['status'])?.toString().trim().toLowerCase() ?? '';
          if (status == 'cancelled' || status == 'canceled') return false;
          final d = _dateOf(o['created_at'] ?? o['createdAt']);
          return d.compareTo(start) >= 0 && d.compareTo(end) <= 0;
        }).toList();

        for (final o in validOrders) {
          final d = _dateOf(o['created_at'] ?? o['createdAt']);
          dailyMap.putIfAbsent(d, () => {'revenue': 0.0, 'units': 0.0});

          final items = (o['items'] as List<dynamic>?) ?? [];
          for (final it in items) {
            if (it is Map) {
              final pName = it['product_name']?.toString() ?? it['name']?.toString() ?? 'Product';
              final catInfo = catalogMap[pName];
              final pId = AppConstants.parseInt(it['product_id'] ?? it['id'] ?? catInfo?['id']);
              final cName = it['category_name']?.toString() ?? it['category']?.toString() ?? catInfo?['category']?.toString() ?? 'General';
              final img = it['image_url']?.toString() ?? it['product_image']?.toString() ?? catInfo?['image_url']?.toString() ?? '';
              final qty = AppConstants.parseInt(it['quantity'], 1);
              final unitPrice = AppConstants.parseDouble(it['price'] ?? catInfo?['price']);
              final rev = AppConstants.parseDouble(it['total'] ?? it['subtotal']) > 0
                  ? AppConstants.parseDouble(it['total'] ?? it['subtotal'])
                  : (unitPrice * qty);

              dailyMap[d]!['revenue'] = dailyMap[d]!['revenue']! + rev;
              dailyMap[d]!['units'] = dailyMap[d]!['units']! + qty;

              final existing = productAgg[pName];
              if (existing == null) {
                productAgg[pName] = {
                  'product_id': pId,
                  'product_name': pName,
                  'name': pName,
                  'category_name': cName,
                  'category': cName,
                  'image_url': img,
                  'product_image': img,
                  'units_sold': qty,
                  'revenue': rev,
                  'price': unitPrice > 0 ? unitPrice : (qty > 0 ? rev / qty : 0.0),
                };
              } else {
                existing['units_sold'] = (existing['units_sold'] as int) + qty;
                existing['revenue'] = (existing['revenue'] as double) + rev;
                if (img.isNotEmpty) {
                  existing['image_url'] = img;
                  existing['product_image'] = img;
                }
              }
            }
          }
        }
      }

      // Add unsold catalog products with 0 units for low-performer tracking
      catalogMap.forEach((name, cat) {
        if (!productAgg.containsKey(name)) {
          productAgg[name] = {
            'product_id': cat['id'],
            'product_name': name,
            'name': name,
            'category_name': cat['category'],
            'category': cat['category'],
            'image_url': cat['image_url'],
            'product_image': cat['image_url'],
            'units_sold': 0,
            'revenue': 0.0,
            'price': cat['price'],
          };
        }
      });

      final totalSalesAll = productAgg.values.fold<double>(
          0.0, (total, p) => total + AppConstants.parseDouble(p['revenue']));

      final allProducts = productAgg.values.map((p) {
        final units = AppConstants.parseInt(p['units_sold']);
        final rev = AppConstants.parseDouble(p['revenue']);
        final price = AppConstants.parseDouble(p['price']);
        final pct = totalSalesAll > 0 ? (rev / totalSalesAll * 100) : 0.0;
        return {
          ...p,
          'total_units_sold': units,
          'units_sold': units,
          'quantity': units,
          'total_sales_value': rev,
          'sales_amount': rev,
          'total_sales': rev,
          'revenue': rev,
          'selling_price': price,
          'price': price,
          'avg_selling_value': price,
          'percentage': double.parse(pct.toStringAsFixed(1)),
          'percentage_contribution': double.parse(pct.toStringAsFixed(1)),
          'growth': 0.0,
        };
      }).toList();

      final sortedByRevenue = List<Map<String, dynamic>>.from(allProducts)
        ..sort((a, b) {
          final c = (b['revenue'] as double).compareTo(a['revenue'] as double);
          if (c != 0) return c;
          return (b['units_sold'] as int).compareTo(a['units_sold'] as int);
        });

      final sortedByUnits = List<Map<String, dynamic>>.from(allProducts)
        ..sort((a, b) {
          final c = (b['units_sold'] as int).compareTo(a['units_sold'] as int);
          if (c != 0) return c;
          return (b['revenue'] as double).compareTo(a['revenue'] as double);
        });

      final sortedByUnitsAsc = List<Map<String, dynamic>>.from(allProducts)
        ..sort((a, b) {
          final c = (a['units_sold'] as int).compareTo(b['units_sold'] as int);
          if (c != 0) return c;
          return (a['revenue'] as double).compareTo(b['revenue'] as double);
        });

      final top5HighValue = sortedByRevenue.take(5).toList();
      final top5MostSold = sortedByUnits.take(5).toList();
      final low5 = sortedByUnitsAsc.take(5).toList();

      final summary = <String, dynamic>{
        'most_units_sold': top5MostSold.isNotEmpty ? top5MostSold.first : null,
        'top_sales_value': top5HighValue.isNotEmpty ? top5HighValue.first : null,
        'best_performer': top5HighValue.isNotEmpty ? top5HighValue.first : null,
        'attention_needed': low5.isNotEmpty ? low5.first : null,
      };

      final dateList = _generateDateList(start, end);
      final dailyTrend = dateList.map((dObj) {
        final dStr = dObj['date']!;
        final dData = dailyMap[dStr];
        final rev = dData != null ? (dData['revenue'] ?? 0.0) : 0.0;
        final units = dData != null ? (dData['units']?.toInt() ?? 0) : 0;
        return {
          'date': dStr,
          'formatted_date': dObj['formatted_date'],
          'total_sales': rev,
          'revenue': rev,
          'sales': rev,
          'units_sold': units,
        };
      }).toList();

      return {
        'success': true,
        'summary': summary,
        'top_5_high_value': top5HighValue,
        'top_5_most_sold': top5MostSold,
        'top_5_by_units': top5MostSold,
        'low_5': low5,
        'daily_trend': dailyTrend,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error calculating product analysis from Firebase: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _getProductAnalysisHttp({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final queryParams = <String>[];
      if (fromDate != null && fromDate.isNotEmpty) {
        queryParams.add('from_date=$fromDate');
      }
      if (toDate != null && toDate.isNotEmpty) {
        queryParams.add('to_date=$toDate');
      }
      if (businessId != null && businessId.isNotEmpty) {
        queryParams.add('business_id=$businessId');
      }

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/product-analysis$queryString');

      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        return {
          'success': false,
          'message': 'Server error: ${response.statusCode}',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error: $e',
      };
    }
  }

  /// Fetch category analysis data for given date range.
  Future<Map<String, dynamic>> getCategoryAnalysis({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _getCategoryAnalysisFirebase(
        fromDate: fromDate,
        toDate: toDate,
        businessId: businessId,
      );
    }
    return _getCategoryAnalysisHttp(
      fromDate: fromDate,
      toDate: toDate,
      businessId: businessId,
    );
  }

  Future<Map<String, dynamic>> _getCategoryAnalysisFirebase({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final bId = businessId ?? await _resolveBusinessId();
      final now = DateTime.now();
      final todayStr =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final end = (toDate != null && toDate.isNotEmpty) ? toDate : todayStr;
      final start = (fromDate != null && fromDate.isNotEmpty)
          ? fromDate
          : '${now.subtract(const Duration(days: 6)).year.toString().padLeft(4, '0')}-${now.subtract(const Duration(days: 6)).month.toString().padLeft(2, '0')}-${now.subtract(const Duration(days: 6)).day.toString().padLeft(2, '0')}';

      final firestore = PosFirebaseService.instance.firestore;

      // 1. Fetch categories to get IDs, names, and product count
      final catalogCategories = <String, Map<String, dynamic>>{};
      try {
        final catSnap = await firestore
            .collection('businesses')
            .doc(bId)
            .collection('categories')
            .get();
        for (final doc in catSnap.docs) {
          final data = doc.data();
          final name = data['name']?.toString() ?? data['category_name']?.toString() ?? '';
          if (name.isNotEmpty) {
            catalogCategories[name] = {
              'id': data['id'] ?? (int.tryParse(doc.id) ?? doc.id.hashCode.abs() % 100000),
              'name': name,
              'product_count': AppConstants.parseInt(data['products_count'] ?? data['product_count']),
            };
          }
        }
      } catch (_) {}

      final catAgg = <String, Map<String, dynamic>>{};
      final dailyMap = <String, Map<String, double>>{};

      // 2. Try pre-aggregated daily summaries
      final summariesSnap = await firestore
          .collection('businesses')
          .doc(bId)
          .collection('daily_summaries')
          .where(FieldPath.documentId, isGreaterThanOrEqualTo: start)
          .where(FieldPath.documentId, isLessThanOrEqualTo: end)
          .get();

      if (summariesSnap.docs.isNotEmpty) {
        for (final doc in summariesSnap.docs) {
          final d = doc.id;
          final dData = doc.data();
          dailyMap.putIfAbsent(d, () => {
            'revenue': AppConstants.parseDouble(dData['total_revenue'] ?? dData['totalRevenue']),
            'units': AppConstants.parseDouble(dData['total_orders'] ?? dData['totalOrders']),
          });

          final catRaw = dData['category_sales'];
          if (catRaw is Map) {
            catRaw.forEach((k, v) {
              if (v is Map) {
                final cName = v['category_name']?.toString() ?? k.toString();
                final catInfo = catalogCategories[cName];
                final cId = AppConstants.parseInt(v['category_id'] ?? v['id'] ?? catInfo?['id']);
                final prodCount = AppConstants.parseInt(v['product_count'] ?? catInfo?['product_count']);
                final qty = AppConstants.parseInt(v['units_sold'] ?? v['unitsSold'] ?? v['quantity'] ?? v['orders']);
                final rev = AppConstants.parseDouble(v['sales'] ?? v['sales_amount'] ?? v['revenue']);

                final existing = catAgg[cName];
                if (existing == null) {
                  catAgg[cName] = {
                    'category_id': cId,
                    'category_name': cName,
                    'name': cName,
                    'product_count': prodCount,
                    'units_sold': qty,
                    'revenue': rev,
                  };
                } else {
                  existing['units_sold'] = (existing['units_sold'] as int) + qty;
                  existing['revenue'] = (existing['revenue'] as double) + rev;
                }
              }
            });
          }
        }
      }

      // 3. Fallback to orders if summaries was empty or had no category sales
      if (catAgg.isEmpty) {
        final orders = await _fetchFirebaseOrders(bId);
        final validOrders = orders.where((o) {
          final status = (o['order_status'] ?? o['orderStatus'] ?? o['status'])?.toString().trim().toLowerCase() ?? '';
          if (status == 'cancelled' || status == 'canceled') return false;
          final d = _dateOf(o['created_at'] ?? o['createdAt']);
          return d.compareTo(start) >= 0 && d.compareTo(end) <= 0;
        }).toList();

        for (final o in validOrders) {
          final d = _dateOf(o['created_at'] ?? o['createdAt']);
          dailyMap.putIfAbsent(d, () => {'revenue': 0.0, 'units': 0.0});

          final items = (o['items'] as List<dynamic>?) ?? [];
          for (final it in items) {
            if (it is Map) {
              final cName = it['category_name']?.toString() ?? it['category']?.toString() ?? 'General';
              final catInfo = catalogCategories[cName];
              final cId = AppConstants.parseInt(it['category_id'] ?? catInfo?['id']);
              final prodCount = AppConstants.parseInt(catInfo?['product_count']);
              final qty = AppConstants.parseInt(it['quantity'], 1);
              final unitPrice = AppConstants.parseDouble(it['price']);
              final rev = AppConstants.parseDouble(it['total'] ?? it['subtotal']) > 0
                  ? AppConstants.parseDouble(it['total'] ?? it['subtotal'])
                  : (unitPrice * qty);

              dailyMap[d]!['revenue'] = dailyMap[d]!['revenue']! + rev;
              dailyMap[d]!['units'] = dailyMap[d]!['units']! + qty;

              final existing = catAgg[cName];
              if (existing == null) {
                catAgg[cName] = {
                  'category_id': cId,
                  'category_name': cName,
                  'name': cName,
                  'product_count': prodCount,
                  'units_sold': qty,
                  'revenue': rev,
                };
              } else {
                existing['units_sold'] = (existing['units_sold'] as int) + qty;
                existing['revenue'] = (existing['revenue'] as double) + rev;
              }
            }
          }
        }
      }

      // Add unsold categories with 0 units for low-performer tracking
      catalogCategories.forEach((name, cat) {
        if (!catAgg.containsKey(name)) {
          catAgg[name] = {
            'category_id': cat['id'],
            'category_name': name,
            'name': name,
            'product_count': cat['product_count'],
            'units_sold': 0,
            'revenue': 0.0,
          };
        }
      });

      final totalSalesAll = catAgg.values.fold<double>(
          0.0, (total, c) => total + AppConstants.parseDouble(c['revenue']));

      final allCategories = catAgg.values.map((c) {
        final units = AppConstants.parseInt(c['units_sold']);
        final rev = AppConstants.parseDouble(c['revenue']);
        final pct = totalSalesAll > 0 ? (rev / totalSalesAll * 100) : 0.0;
        final prodCount = AppConstants.parseInt(c['product_count']);
        return {
          ...c,
          'product_count': prodCount,
          'products_count': prodCount,
          'total_units_sold': units,
          'units_sold': units,
          'quantity': units,
          'total_sales_value': rev,
          'sales_amount': rev,
          'total_sales': rev,
          'revenue': rev,
          'avg_selling_value': units > 0 ? (rev / units) : 0.0,
          'percentage': double.parse(pct.toStringAsFixed(1)),
          'percentage_contribution': double.parse(pct.toStringAsFixed(1)),
          'share': double.parse(pct.toStringAsFixed(1)),
          'sharePct': double.parse(pct.toStringAsFixed(1)),
          'growth': 0.0,
        };
      }).toList();

      final sortedByRevenue = List<Map<String, dynamic>>.from(allCategories)
        ..sort((a, b) {
          final c = (b['revenue'] as double).compareTo(a['revenue'] as double);
          if (c != 0) return c;
          return (b['units_sold'] as int).compareTo(a['units_sold'] as int);
        });

      final sortedByUnits = List<Map<String, dynamic>>.from(allCategories)
        ..sort((a, b) {
          final c = (b['units_sold'] as int).compareTo(a['units_sold'] as int);
          if (c != 0) return c;
          return (b['revenue'] as double).compareTo(a['revenue'] as double);
        });

      final sortedByUnitsAsc = List<Map<String, dynamic>>.from(allCategories)
        ..sort((a, b) {
          final c = (a['units_sold'] as int).compareTo(b['units_sold'] as int);
          if (c != 0) return c;
          return (a['revenue'] as double).compareTo(b['revenue'] as double);
        });

      final top5HighValue = sortedByRevenue.take(5).toList();
      final top5MostSold = sortedByUnits.take(5).toList();
      final low5 = sortedByUnitsAsc.take(5).toList();

      final summary = <String, dynamic>{
        'most_units_sold': top5MostSold.isNotEmpty ? top5MostSold.first : null,
        'top_sales_value': top5HighValue.isNotEmpty ? top5HighValue.first : null,
        'best_performer': top5HighValue.isNotEmpty ? top5HighValue.first : null,
        'attention_needed': low5.isNotEmpty ? low5.first : null,
      };

      final dateList = _generateDateList(start, end);
      final dailyTrend = dateList.map((dObj) {
        final dStr = dObj['date']!;
        final dData = dailyMap[dStr];
        final rev = dData != null ? (dData['revenue'] ?? 0.0) : 0.0;
        final units = dData != null ? (dData['units']?.toInt() ?? 0) : 0;
        return {
          'date': dStr,
          'formatted_date': dObj['formatted_date'],
          'total_sales': rev,
          'revenue': rev,
          'sales': rev,
          'units_sold': units,
        };
      }).toList();

      return {
        'success': true,
        'summary': summary,
        'top_5_high_value': top5HighValue,
        'top_5_most_sold': top5MostSold,
        'top_5_by_units': top5MostSold,
        'low_5': low5,
        'daily_trend': dailyTrend,
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error calculating category analysis from Firebase: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _getCategoryAnalysisHttp({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final queryParams = <String>[];
      if (fromDate != null && fromDate.isNotEmpty) {
        queryParams.add('from_date=$fromDate');
      }
      if (toDate != null && toDate.isNotEmpty) {
        queryParams.add('to_date=$toDate');
      }
      if (businessId != null && businessId.isNotEmpty) {
        queryParams.add('business_id=$businessId');
      }

      final queryString = queryParams.isNotEmpty ? '?${queryParams.join('&')}' : '';
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/category-analysis$queryString');

      final response = await client.get(uri, headers: AppConstants.apiHeaders).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        return {
          'success': false,
          'message': 'Server error: ${response.statusCode}',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error: $e',
      };
    }
  }

  /// Seed sample data if database is empty
  Future<Map<String, dynamic>> seedSampleData() async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _seedSampleDataFirebase();
    }

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/seed');
      final response = await client.post(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 30));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Failed to seed data: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _seedSampleDataFirebase() async {
    try {
      final businessId = await _resolveBusinessId();
      final firestore = PosFirebaseService.instance.firestore;
      final ordersRef =
          firestore.collection('businesses').doc(businessId).collection('orders');

      final now = DateTime.now();
      final demoOrders = <Map<String, dynamic>>[];

      // Generate demo completed orders for the past 7 days
      final demoProducts = [
        {'id': 1, 'name': 'Classic Burger', 'cat': 'Burgers', 'cat_id': 1, 'price': 120.0},
        {'id': 2, 'name': 'Cheese Pizza', 'cat': 'Pizzas', 'cat_id': 2, 'price': 250.0},
        {'id': 3, 'name': 'Crispy Fries', 'cat': 'Sides', 'cat_id': 3, 'price': 80.0},
        {'id': 4, 'name': 'Cold Coffee', 'cat': 'Beverages', 'cat_id': 4, 'price': 90.0},
        {'id': 5, 'name': 'Veggie Sandwich', 'cat': 'Sandwiches', 'cat_id': 5, 'price': 110.0},
      ];

      for (int dayOffset = 6; dayOffset >= 0; dayOffset--) {
        final orderDt = now.subtract(Duration(days: dayOffset, hours: (dayOffset * 2) % 8));
        final dateStr =
            '${orderDt.year.toString().padLeft(4, '0')}-${orderDt.month.toString().padLeft(2, '0')}-${orderDt.day.toString().padLeft(2, '0')}';
        final orderId = 880000 + dayOffset * 10 + 1;
        final p1 = demoProducts[dayOffset % demoProducts.length];
        final p2 = demoProducts[(dayOffset + 1) % demoProducts.length];

        final q1 = 1 + (dayOffset % 3);
        final q2 = 1 + ((dayOffset + 1) % 2);

        final items = [
          {
            'product_id': p1['id'],
            'product_name': p1['name'],
            'category_id': p1['cat_id'],
            'category_name': p1['cat'],
            'quantity': q1,
            'price': p1['price'],
            'total': (p1['price'] as double) * q1,
          },
          {
            'product_id': p2['id'],
            'product_name': p2['name'],
            'category_id': p2['cat_id'],
            'category_name': p2['cat'],
            'quantity': q2,
            'price': p2['price'],
            'total': (p2['price'] as double) * q2,
          },
        ];

        final subtotal = (p1['price'] as double) * q1 + (p2['price'] as double) * q2;
        final tax = subtotal * 0.05;
        final grand = subtotal + tax;

        demoOrders.add({
          'id': orderId,
          'order_id': orderId,
          'order_number': 'DEMO-$orderId',
          'order_status': 'Completed',
          'order_type': dayOffset % 2 == 0 ? 'DineIn' : 'QuickSale',
          'table_name': dayOffset % 2 == 0 ? 'Table ${(dayOffset % 4) + 1}' : null,
          'customer_name': 'Sample Guest',
          'payment_method': dayOffset % 3 == 0 ? 'UPI' : 'Cash',
          'items': items,
          'subtotal': subtotal,
          'discount_amount': 0.0,
          'tax_amount': tax,
          'grand_total': grand,
          'created_at': '${dateStr}T12:00:00.000Z',
        });
      }

      for (final order in demoOrders) {
        await ordersRef.doc(order['id'].toString()).set(order);
        await OrderService.instance.recordOrderInDailySummary(businessId, order);
      }

      return {
        'success': true,
        'message': 'Sample analytics data seeded successfully',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Error seeding sample data in Firebase: $e',
      };
    }
  }

  // ── Report Job Methods ──────────────────────────────────────────

  /// Create a background report job. Returns immediately with a job_id.
  Future<Map<String, dynamic>> createReportJob({
    required String startDate,
    required String endDate,
  }) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _createReportJobFirebase(startDate: startDate, endDate: endDate);
    }

    try {
      final uri = Uri.parse('${AppConstants.baseUrl}/api/analytics/report-jobs');
      final response = await client.post(
        uri,
        headers: {
          ...AppConstants.apiHeaders,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'start_date': startDate,
          'end_date': endDate,
        }),
      ).timeout(const Duration(seconds: 10));

      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      return {
        'success': false,
        'message': 'Failed to create report job: $e',
      };
    }
  }

  Future<Map<String, dynamic>> _createReportJobFirebase({
    required String startDate,
    required String endDate,
  }) async {
    final businessId = await _resolveBusinessId();
    final jobId = 'job_${DateTime.now().millisecondsSinceEpoch}';

    // 1. Initialize Firestore Job Document with PROCESSING status
    DocumentReference? jobRef;
    try {
      jobRef = PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(businessId)
          .collection('report_jobs')
          .doc(jobId);

      await jobRef.set({
        'job_id': jobId,
        'business_id': businessId,
        'status': 'PROCESSING',
        'progress': 15,
        'start_date': startDate,
        'end_date': endDate,
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Firestore report_jobs write warning (fallback active): $e');
    }

    try {
      // 2. Query Analytics Aggregation for date range
      final analyticsData = await _getAnalyticsFirebase(
        startDate: startDate,
        endDate: endDate,
      );

      final stats = analyticsData['stats'] is Map
          ? Map<String, dynamic>.from(analyticsData['stats'] as Map)
          : <String, dynamic>{};

      // Safely extract and normalize breakdowns (handles both Map and List structures)
      final List<dynamic> paymentBreakdown = [];
      final rawPayment = analyticsData['payment_breakdown'];
      if (rawPayment is List) {
        paymentBreakdown.addAll(rawPayment);
      } else if (rawPayment is Map) {
        rawPayment.forEach((method, val) {
          if (val is Map) {
            final count = val['order_count'] ?? val['count'] ?? val['transaction_count'] ?? 0;
            final amount = AppConstants.parseDouble(val['total_amount'] ?? val['amount'] ?? val['total']);
            final pct = AppConstants.parseDouble(val['percentage']);
            paymentBreakdown.add({
              'payment_method': method.toString(),
              'order_count': AppConstants.parseInt(count),
              'total_amount': amount,
              'percentage': pct,
            });
          } else {
            paymentBreakdown.add({
              'payment_method': method.toString(),
              'order_count': 1,
              'total_amount': AppConstants.parseDouble(val),
              'percentage': 0.0,
            });
          }
        });
      }

      final List<dynamic> orderTypeBreakdown = [];
      final rawOrderType = analyticsData['order_type_breakdown'];
      if (rawOrderType is List) {
        orderTypeBreakdown.addAll(rawOrderType);
      } else if (rawOrderType is Map) {
        rawOrderType.forEach((type, val) {
          if (val is Map) {
            final count = val['order_count'] ?? val['count'] ?? 0;
            final amount = AppConstants.parseDouble(val['total_amount'] ?? val['amount'] ?? val['revenue'] ?? val['total']);
            final pct = AppConstants.parseDouble(val['percentage']);
            orderTypeBreakdown.add({
              'order_type': type.toString(),
              'order_count': AppConstants.parseInt(count),
              'total_amount': amount,
              'percentage': pct,
            });
          } else {
            orderTypeBreakdown.add({
              'order_type': type.toString(),
              'order_count': 1,
              'total_amount': AppConstants.parseDouble(val),
              'percentage': 0.0,
            });
          }
        });
      }

      final List<dynamic> productAnalysis = [];
      final rawProducts = analyticsData['product_analysis'];
      if (rawProducts is List) {
        productAnalysis.addAll(rawProducts);
      } else if (rawProducts is Map) {
        productAnalysis.addAll(rawProducts.values);
      }

      final List<dynamic> categoryAnalysis = [];
      final rawCategories = analyticsData['category_analysis'];
      if (rawCategories is List) {
        categoryAnalysis.addAll(rawCategories);
      } else if (rawCategories is Map) {
        categoryAnalysis.addAll(rawCategories.values);
      }

      if (jobRef != null) {
        try {
          await jobRef.update({
            'progress': 50,
            'updated_at': FieldValue.serverTimestamp(),
          });
        } catch (_) {}
      }

      // 3. Generate High-Fidelity PDF Report via OrderPdfService & Save to Downloads/IQPOS/Reports
      final user = await AuthService.instance.getStoredUser();
      final businessName = (user?.companyName.isNotEmpty == true)
          ? user!.companyName
          : 'IQ Restaurant POS';

      final pdfFile = await OrderPdfService.instance.generateAnalyticsReportPdf(
        stats: stats,
        paymentBreakdown: paymentBreakdown,
        orderTypeBreakdown: orderTypeBreakdown,
        productAnalysis: productAnalysis,
        categoryAnalysis: categoryAnalysis,
        startDate: startDate,
        endDate: endDate,
        businessName: businessName,
        businessId: businessId,
        saveToReportsFolder: true,
      );

      final pdfBytes = await pdfFile.readAsBytes();
      _reportJobCache[jobId] = pdfBytes;

      final completedMeta = {
        'job_id': jobId,
        'business_id': businessId,
        'status': 'COMPLETED',
        'progress': 100,
        'start_date': startDate,
        'end_date': endDate,
        'file_name': p.basename(pdfFile.path),
        'file_path': pdfFile.path,
        'file_size': pdfBytes.length,
        'stats_summary': {
          'total_revenue': stats['total_revenue'] ?? 0.0,
          'total_orders': stats['total_orders'] ?? 0,
          'net_sales': stats['net_sales'] ?? 0.0,
        },
      };

      if (jobRef != null) {
        try {
          await jobRef.update({
            ...completedMeta,
            'completed_at': FieldValue.serverTimestamp(),
            'updated_at': FieldValue.serverTimestamp(),
          });
        } catch (_) {}
      }

      _reportJobMeta[jobId] = {
        ...completedMeta,
        'completed_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      };

      return {
        'success': true,
        'job_id': jobId,
        'message': 'Report job created successfully',
        'job': _reportJobMeta[jobId],
      };
    } catch (e) {
      if (jobRef != null) {
        try {
          await jobRef.update({
            'status': 'FAILED',
            'error_message': e.toString(),
            'updated_at': FieldValue.serverTimestamp(),
          });
        } catch (_) {}
      }

      return {
        'success': false,
        'message': 'Error creating report job: $e',
      };
    }
  }

  /// Poll the status of a specific report job from Firestore with in-memory fallback.
  Future<Map<String, dynamic>> getReportJobStatus(String jobId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final businessId = await _resolveBusinessId();
        final doc = await PosFirebaseService.instance.firestore
            .collection('businesses')
            .doc(businessId)
            .collection('report_jobs')
            .doc(jobId)
            .get();

        if (doc.exists && doc.data() != null) {
          final data = Map<String, dynamic>.from(doc.data()!);
          return {'success': true, 'job': data};
        }
      } catch (e) {
        debugPrint('Firestore getReportJobStatus fallback to cache: $e');
      }

      final meta = _reportJobMeta[jobId] ?? {
        'job_id': jobId,
        'status': 'COMPLETED',
        'progress': 100,
      };
      return {'success': true, 'job': meta};
    }

    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/analytics/report-jobs/$jobId',
      );
      final response = await client.get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {'success': false, 'message': 'Status ${response.statusCode}'};
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// Get the most recent report job from Firestore (for app reopen state restoration).
  Future<Map<String, dynamic>> getLatestReportJob() async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      try {
        final businessId = await _resolveBusinessId();
        final snap = await PosFirebaseService.instance.firestore
            .collection('businesses')
            .doc(businessId)
            .collection('report_jobs')
            .orderBy('created_at', descending: true)
            .limit(1)
            .get();

        if (snap.docs.isNotEmpty) {
          return {'success': true, 'job': snap.docs.first.data()};
        }
      } catch (e) {
        debugPrint('Firestore getLatestReportJob fallback: $e');
      }

      if (_reportJobMeta.isNotEmpty) {
        final latest = _reportJobMeta.values.last;
        return {'success': true, 'job': latest};
      }
      return {'success': true, 'job': null};
    }

    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/analytics/report-jobs/latest',
      );
      final response = await client.get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return {'success': false, 'message': 'Status ${response.statusCode}'};
    } catch (e) {
      return {'success': false, 'message': 'Network error: $e'};
    }
  }

  /// Real-time stream of background report jobs for the active business.
  Stream<List<Map<String, dynamic>>> streamReportJobs({int limit = 20}) async* {
    if (!AppConstants.useFirebaseBackend || !PosFirebaseService.instance.isInitialized) {
      yield _reportJobMeta.values.toList();
      return;
    }

    try {
      final businessId = await _resolveBusinessId();
      yield* PosFirebaseService.instance.firestore
          .collection('businesses')
          .doc(businessId)
          .collection('report_jobs')
          .orderBy('created_at', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((d) => d.data()).toList());
    } catch (e) {
      yield _reportJobMeta.values.toList();
    }
  }

  /// Download the report PDF as raw bytes.
  Future<List<int>?> downloadReportPdfBytes(String jobId) async {
    if (AppConstants.useFirebaseBackend && PosFirebaseService.instance.isInitialized) {
      return _reportJobCache[jobId];
    }

    try {
      final uri = Uri.parse(
        '${AppConstants.baseUrl}/api/analytics/report-jobs/$jobId/download',
      );
      final response = await client.get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 60));

      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// The full download URL for a report job's PDF.
  String getReportPdfDownloadUrl(String jobId) {
    return '${AppConstants.baseUrl}/api/analytics/report-jobs/$jobId/download';
  }
}
