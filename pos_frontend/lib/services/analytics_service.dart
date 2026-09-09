import 'package:flutter/foundation.dart';
import '../data/database_service.dart';

class AnalyticsService {
  AnalyticsService._();
  static final AnalyticsService instance = AnalyticsService._();

  static const List<String> _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const List<String> _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  // ── Overview Analytics ──────────────────────────────────────
  Future<Map<String, dynamic>> getAnalytics({
    String? startDate,
    String? endDate,
  }) async {
    try {
      final db = DatabaseService.instance.db;

      final start = startDate ?? DateTime.now().subtract(const Duration(days: 6)).toIso8601String().substring(0, 10);
      final end = endDate ?? DateTime.now().toIso8601String().substring(0, 10);

      final whereClauses = <String>[];
      final whereArgs = <dynamic>[];

      whereClauses.add('substr(created_at, 1, 10) >= ?');
      whereArgs.add(start);
      whereClauses.add('substr(created_at, 1, 10) <= ?');
      whereArgs.add(end);

      final whereStr = whereClauses.join(' AND ');

      // Total orders by status
      final orderCountsRes = await db.rawQuery('''
        SELECT COUNT(*) AS total,
               COALESCE(SUM(CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END), 0) AS completed,
               COALESCE(SUM(CASE WHEN order_status IN ('Pending', 'KitchenIn') THEN 1 ELSE 0 END), 0) AS pending,
               COALESCE(SUM(CASE WHEN order_status = 'Cancelled' THEN 1 ELSE 0 END), 0) AS cancelled,
               COALESCE(SUM(CASE WHEN order_status != 'Cancelled' THEN grand_total ELSE 0 END), 0) AS total_revenue,
               COALESCE(SUM(CASE WHEN order_status != 'Cancelled' THEN subtotal ELSE 0 END), 0) AS gross_sales,
               COALESCE(SUM(CASE WHEN order_status != 'Cancelled' THEN tax_amount ELSE 0 END), 0) AS total_tax,
               COALESCE(SUM(CASE WHEN order_status != 'Cancelled' THEN discount_amount ELSE 0 END), 0) AS total_discounts,
               COALESCE(AVG(CASE WHEN order_status != 'Cancelled' THEN grand_total ELSE NULL END), 0) AS average_order_value
        FROM orders
        WHERE $whereStr
      ''', whereArgs);

      final oc = orderCountsRes.first;
      final totalOrders = (oc['total'] as num?)?.toInt() ?? 0;
      final completedOrders = (oc['completed'] as num?)?.toInt() ?? 0;
      final pendingOrders = (oc['pending'] as num?)?.toInt() ?? 0;
      final cancelledOrders = (oc['cancelled'] as num?)?.toInt() ?? 0;
      final totalRevenue = (oc['total_revenue'] as num?)?.toDouble() ?? 0.0;
      final grossSales = (oc['gross_sales'] as num?)?.toDouble() ?? 0.0;
      final totalTax = (oc['total_tax'] as num?)?.toDouble() ?? 0.0;
      final totalDiscounts = (oc['total_discounts'] as num?)?.toDouble() ?? 0.0;
      final averageOrderValue = (oc['average_order_value'] as num?)?.toDouble() ?? 0.0;

      final completionRate = totalOrders > 0 ? ((completedOrders / totalOrders) * 100).round() : 0;
      final cancellationRate = totalOrders > 0 ? ((cancelledOrders / totalOrders) * 100).round() : 0;

      // Build daily data series between start and end
      final startDt = DateTime.tryParse(start) ?? DateTime.now().subtract(const Duration(days: 6));
      final endDt = DateTime.tryParse(end) ?? DateTime.now();
      final daysCount = endDt.difference(startDt).inDays + 1;

      final dailyData = <Map<String, dynamic>>[];
      for (int i = 0; i < (daysCount > 0 ? daysCount : 7); i++) {
        final cur = startDt.add(Duration(days: i));
        final dateStr = cur.toIso8601String().substring(0, 10);
        final dayAbbr = _dayNames[cur.weekday - 1];
        final formattedDate = '${_monthNames[cur.month - 1]} ${cur.day}';

        final dayRes = await db.rawQuery('''
          SELECT COALESCE(SUM(grand_total), 0) AS revenue,
                 COUNT(*) AS count
          FROM orders
          WHERE order_status != 'Cancelled' AND substr(created_at, 1, 10) = ?
        ''', [dateStr]);

        final dayRev = (dayRes.first['revenue'] as num?)?.toDouble() ?? 0.0;
        final dayCnt = (dayRes.first['count'] as num?)?.toInt() ?? 0;

        dailyData.add({
          'date': dateStr,
          'day': dayAbbr,
          'formatted_date': formattedDate,
          'revenue': dayRev,
          'total_orders': dayCnt,
          'orders': dayCnt,
        });
      }

      // Payment breakdown
      final paymentRows = await db.rawQuery('''
        SELECT payment_method,
               COUNT(*) AS count,
               COALESCE(SUM(grand_total), 0) AS amount
        FROM orders
        WHERE order_status != 'Cancelled' AND $whereStr
        GROUP BY payment_method
      ''', whereArgs);

      // Order type breakdown
      final typeRows = await db.rawQuery('''
        SELECT order_type,
               COUNT(*) AS count,
               COALESCE(SUM(grand_total), 0) AS amount
        FROM orders
        WHERE order_status != 'Cancelled' AND $whereStr
        GROUP BY order_type
      ''', whereArgs);

      final stats = {
        'total_orders': totalOrders,
        'completed_orders': completedOrders,
        'pending_orders': pendingOrders,
        'cancelled_orders': cancelledOrders,
        'completion_rate': completionRate,
        'cancellation_rate': cancellationRate,
        'orders_growth': 0.0,
        'revenue_growth': 0.0,
        'total_revenue': totalRevenue,
        'total_sales': grossSales,
        'total_discount': totalDiscounts,
        'total_tax': totalTax,
        'net_sales': totalRevenue - totalTax,
        'average_order_value': averageOrderValue,
      };

      return {
        'success': true,
        'stats': stats,
        'daily_data': dailyData,
        'summary': stats,
        'payment_breakdown': paymentRows,
        'order_type_breakdown': typeRows,
      };
    } catch (e) {
      debugPrint('[AnalyticsService] getAnalytics error: $e');
      return {
        'success': false,
        'message': 'Error: $e',
        'stats': <String, dynamic>{},
        'daily_data': <Map<String, dynamic>>[],
      };
    }
  }

  // ── Product Analysis ─────────────────────────────────────────
  Future<Map<String, dynamic>> getProductAnalysis({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final db = DatabaseService.instance.db;

      final start = (fromDate != null && fromDate.isNotEmpty)
          ? fromDate
          : DateTime.now().subtract(const Duration(days: 6)).toIso8601String().substring(0, 10);
      final end = (toDate != null && toDate.isNotEmpty)
          ? toDate
          : DateTime.now().toIso8601String().substring(0, 10);

      final whereClauses = <String>["o.order_status != 'Cancelled'"];
      final whereArgs = <dynamic>[];

      if (start.isNotEmpty) {
        whereClauses.add('substr(o.created_at, 1, 10) >= ?');
        whereArgs.add(start);
      }
      if (end.isNotEmpty) {
        whereClauses.add('substr(o.created_at, 1, 10) <= ?');
        whereArgs.add(end);
      }

      final whereStr = whereClauses.join(' AND ');

      final rows = await db.rawQuery('''
        SELECT oi.product_id,
               oi.product_name AS name,
               oi.product_name AS product_name,
               COALESCE(c.name, 'General') AS category_name,
               COALESCE(c.name, 'General') AS category,
               p.image_url AS product_image,
               p.image_url AS image_url,
               COALESCE(SUM(oi.quantity), 0) AS units_sold,
               COALESCE(SUM(oi.quantity), 0) AS total_units_sold,
               COALESCE(SUM(oi.quantity), 0) AS total_quantity,
               COALESCE(SUM(oi.total), 0) AS revenue,
               COALESCE(SUM(oi.total), 0) AS total_sales_value,
               COALESCE(SUM(oi.total), 0) AS sales_amount,
               COALESCE(SUM(oi.total), 0) AS total_revenue,
               AVG(oi.price) AS price,
               AVG(oi.price) AS selling_price
        FROM order_items oi
        JOIN orders o ON oi.order_id = o.id
        LEFT JOIN products p ON oi.product_id = p.id
        LEFT JOIN categories c ON p.category_id = c.id
        WHERE $whereStr
        GROUP BY oi.product_name
        ORDER BY revenue DESC
      ''', whereArgs);

      final totalRev = rows.fold<double>(0.0, (sum, r) => sum + ((r['revenue'] as num?)?.toDouble() ?? 0.0));
      final totalUnits = rows.fold<int>(0, (sum, r) => sum + ((r['units_sold'] as num?)?.toInt() ?? 0));

      final processedRows = rows.map((r) {
        final map = Map<String, dynamic>.from(r);
        final rev = (map['revenue'] as num?)?.toDouble() ?? 0.0;
        final pct = totalRev > 0 ? (rev / totalRev * 100) : 0.0;
        map['percentage'] = double.parse(pct.toStringAsFixed(1));
        map['percentage_contribution'] = map['percentage'];
        return map;
      }).toList();

      final rawTop5HighValue = processedRows.take(5).toList();
      final sortedByUnits = List<Map<String, dynamic>>.from(processedRows)
        ..sort((a, b) => ((b['units_sold'] as num?) ?? 0).compareTo((a['units_sold'] as num?) ?? 0));
      final rawTop5MostSold = sortedByUnits.take(5).toList();
      final low5 = sortedByUnits.reversed.take(5).toList();

      final top5HighValue = _computeTop5Percentages(rawTop5HighValue, 'revenue');
      final top5MostSold = _computeTop5Percentages(rawTop5MostSold, 'units_sold');

      final discountRes = await db.rawQuery('''
        SELECT COALESCE(SUM(discount_amount), 0) AS total_discounts
        FROM orders o
        WHERE $whereStr
      ''', whereArgs);
      final totalDiscounts = (discountRes.first['total_discounts'] as num?)?.toDouble() ?? 0.0;

      final mostUnitsProduct = sortedByUnits.isNotEmpty ? sortedByUnits.first : null;
      final leastUnitsProduct = sortedByUnits.isNotEmpty ? sortedByUnits.last : null;
      final topSalesProduct = processedRows.isNotEmpty ? processedRows.first : null;

      // Daily trend series for line chart
      final startDt = DateTime.tryParse(start) ?? DateTime.now().subtract(const Duration(days: 6));
      final endDt = DateTime.tryParse(end) ?? DateTime.now();
      final daysCount = endDt.difference(startDt).inDays + 1;

      final dailyTrend = <Map<String, dynamic>>[];
      for (int i = 0; i < (daysCount > 0 ? daysCount : 7); i++) {
        final cur = startDt.add(Duration(days: i));
        final dateStr = cur.toIso8601String().substring(0, 10);
        final formattedDate = '${_monthNames[cur.month - 1]} ${cur.day}';

        final dayRes = await db.rawQuery('''
          SELECT COALESCE(SUM(oi.total), 0) AS total_sales
          FROM order_items oi
          JOIN orders o ON oi.order_id = o.id
          WHERE o.order_status != 'Cancelled' AND substr(o.created_at, 1, 10) = ?
        ''', [dateStr]);

        final daySales = (dayRes.first['total_sales'] as num?)?.toDouble() ?? 0.0;

        dailyTrend.add({
          'date': dateStr,
          'formatted_date': formattedDate,
          'total_sales': daySales,
        });
      }

      return {
        'success': true,
        'summary': {
          'total_products_sold': totalUnits,
          'total_product_revenue': totalRev,
          'total_discounts': totalDiscounts,
          'active_products_count': processedRows.length,
          'most_units_sold': mostUnitsProduct != null ? {
            'product_name': mostUnitsProduct['product_name'],
            'total_units_sold': mostUnitsProduct['units_sold'],
          } : null,
          'attention_needed': leastUnitsProduct != null ? {
            'product_name': leastUnitsProduct['product_name'],
            'total_units_sold': leastUnitsProduct['units_sold'],
          } : null,
          'top_sales_value': topSalesProduct != null ? {
            'product_name': topSalesProduct['product_name'],
            'total_sales': topSalesProduct['revenue'],
          } : null,
          'best_performer': topSalesProduct != null ? {
            'product_name': topSalesProduct['product_name'],
            'total_units_sold': topSalesProduct['units_sold'],
            'total_sales': topSalesProduct['revenue'],
          } : null,
        },
        'top_5_high_value': top5HighValue,
        'top_5': top5HighValue,
        'top_5_most_sold': top5MostSold,
        'top_5_by_units': top5MostSold,
        'low_5': low5,
        'daily_trend': dailyTrend,
        'products': processedRows,
      };
    } catch (e) {
      debugPrint('[AnalyticsService] getProductAnalysis error: $e');
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  // ── Category Analysis ────────────────────────────────────────
  Future<Map<String, dynamic>> getCategoryAnalysis({
    String? fromDate,
    String? toDate,
    String? businessId,
  }) async {
    try {
      final db = DatabaseService.instance.db;

      final start = (fromDate != null && fromDate.isNotEmpty)
          ? fromDate
          : DateTime.now().subtract(const Duration(days: 6)).toIso8601String().substring(0, 10);
      final end = (toDate != null && toDate.isNotEmpty)
          ? toDate
          : DateTime.now().toIso8601String().substring(0, 10);

      final whereClauses = <String>["o.order_status != 'Cancelled'"];
      final whereArgs = <dynamic>[];

      if (start.isNotEmpty) {
        whereClauses.add('substr(o.created_at, 1, 10) >= ?');
        whereArgs.add(start);
      }
      if (end.isNotEmpty) {
        whereClauses.add('substr(o.created_at, 1, 10) <= ?');
        whereArgs.add(end);
      }

      final whereStr = whereClauses.join(' AND ');

      final rows = await db.rawQuery('''
        SELECT COALESCE(c.name, 'Uncategorized') AS category_name,
               COALESCE(c.name, 'Uncategorized') AS name,
               COUNT(DISTINCT oi.product_name) AS product_count,
               COALESCE(SUM(oi.quantity), 0) AS units_sold,
               COALESCE(SUM(oi.quantity), 0) AS total_units_sold,
               COALESCE(SUM(oi.quantity), 0) AS total_units,
               COALESCE(SUM(oi.quantity), 0) AS total_quantity,
               COALESCE(SUM(oi.total), 0) AS revenue,
               COALESCE(SUM(oi.total), 0) AS total_sales_value,
               COALESCE(SUM(oi.total), 0) AS sales_amount,
               COALESCE(SUM(oi.total), 0) AS total_revenue,
               AVG(oi.price) AS avg_selling_value
        FROM order_items oi
        JOIN orders o ON oi.order_id = o.id
        LEFT JOIN products p ON oi.product_id = p.id
        LEFT JOIN categories c ON p.category_id = c.id
        WHERE $whereStr
        GROUP BY COALESCE(c.name, 'Uncategorized')
        ORDER BY revenue DESC
      ''', whereArgs);

      final totalCatRev = rows.fold<double>(0.0, (sum, r) => sum + ((r['revenue'] as num?)?.toDouble() ?? 0.0));

      final processedRows = rows.map((r) {
        final map = Map<String, dynamic>.from(r);
        final rev = (map['revenue'] as num?)?.toDouble() ?? 0.0;
        final pct = totalCatRev > 0 ? (rev / totalCatRev * 100) : 0.0;
        map['percentage'] = double.parse(pct.toStringAsFixed(1));
        map['percentage_contribution'] = map['percentage'];
        return map;
      }).toList();

      final rawTop5HighValue = processedRows.take(5).toList();
      final sortedByUnits = List<Map<String, dynamic>>.from(processedRows)
        ..sort((a, b) => ((b['total_units'] as num?) ?? 0).compareTo((a['total_units'] as num?) ?? 0));
      final rawTop5MostSold = sortedByUnits.take(5).toList();
      final low5 = sortedByUnits.reversed.take(5).toList();

      final top5HighValue = _computeTop5Percentages(rawTop5HighValue, 'revenue');
      final top5MostSold = _computeTop5Percentages(rawTop5MostSold, 'total_units');

      final discountRes = await db.rawQuery('''
        SELECT COALESCE(SUM(discount_amount), 0) AS total_discounts
        FROM orders o
        WHERE $whereStr
      ''', whereArgs);
      final totalDiscounts = (discountRes.first['total_discounts'] as num?)?.toDouble() ?? 0.0;

      final mostUnitsCategory = sortedByUnits.isNotEmpty ? sortedByUnits.first : null;
      final leastUnitsCategory = sortedByUnits.isNotEmpty ? sortedByUnits.last : null;
      final topSalesCategory = processedRows.isNotEmpty ? processedRows.first : null;

      // Daily trend series for line chart
      final startDt = DateTime.tryParse(start) ?? DateTime.now().subtract(const Duration(days: 6));
      final endDt = DateTime.tryParse(end) ?? DateTime.now();
      final daysCount = endDt.difference(startDt).inDays + 1;

      final dailyTrend = <Map<String, dynamic>>[];
      for (int i = 0; i < (daysCount > 0 ? daysCount : 7); i++) {
        final cur = startDt.add(Duration(days: i));
        final dateStr = cur.toIso8601String().substring(0, 10);
        final formattedDate = '${_monthNames[cur.month - 1]} ${cur.day}';

        final dayRes = await db.rawQuery('''
          SELECT COALESCE(SUM(oi.total), 0) AS total_sales
          FROM order_items oi
          JOIN orders o ON oi.order_id = o.id
          WHERE o.order_status != 'Cancelled' AND substr(o.created_at, 1, 10) = ?
        ''', [dateStr]);

        final daySales = (dayRes.first['total_sales'] as num?)?.toDouble() ?? 0.0;

        dailyTrend.add({
          'date': dateStr,
          'formatted_date': formattedDate,
          'total_sales': daySales,
        });
      }

      return {
        'success': true,
        'summary': {
          'total_categories_count': processedRows.length,
          'total_category_revenue': totalCatRev,
          'total_discounts': totalDiscounts,
          'top_category_name': processedRows.isNotEmpty ? processedRows.first['category_name'] : 'N/A',
          'most_units_sold': mostUnitsCategory != null ? {
            'category_name': mostUnitsCategory['category_name'],
            'total_units_sold': mostUnitsCategory['total_units'],
          } : null,
          'attention_needed': leastUnitsCategory != null ? {
            'category_name': leastUnitsCategory['category_name'],
            'total_units_sold': leastUnitsCategory['total_units'],
          } : null,
          'top_sales_value': topSalesCategory != null ? {
            'category_name': topSalesCategory['category_name'],
            'total_sales': topSalesCategory['revenue'],
          } : null,
          'best_performer': topSalesCategory != null ? {
            'category_name': topSalesCategory['category_name'],
            'total_units_sold': topSalesCategory['total_units'],
            'total_sales': topSalesCategory['revenue'],
          } : null,
        },
        'top_5_high_value': top5HighValue,
        'top_5': top5HighValue,
        'top_5_most_sold': top5MostSold,
        'top_5_by_units': top5MostSold,
        'low_5': low5,
        'daily_trend': dailyTrend,
        'categories': processedRows,
      };
    } catch (e) {
      debugPrint('[AnalyticsService] getCategoryAnalysis error: $e');
      return {'success': false, 'message': 'Error: $e'};
    }
  }

  // ── Seed Sample Data (if DB has 0 orders) ───────────────────
  Future<bool> seedSampleData() async {
    try {
      final db = DatabaseService.instance.db;
      final now = DateTime.now();

      // Check if orders already exist
      final countRes = await db.rawQuery('SELECT COUNT(*) AS cnt FROM orders');
      final count = (countRes.first['cnt'] as num?)?.toInt() ?? 0;
      if (count > 0) return true;

      // Sample order seeding across the last 7 days
      final sampleItems = [
        {'name': 'Margherita Pizza', 'price': 250.0, 'category_id': 1},
        {'name': 'Veg Supreme Pizza', 'price': 380.0, 'category_id': 1},
        {'name': 'Paneer Tikka Roll', 'price': 180.0, 'category_id': 2},
        {'name': 'Cold Coffee', 'price': 120.0, 'category_id': 3},
        {'name': 'Chocolate Brownie', 'price': 150.0, 'category_id': 4},
      ];

      for (int i = 6; i >= 0; i--) {
        final d = now.subtract(Duration(days: i));
        final dtStr = d.toIso8601String().substring(0, 19).replaceAll('T', ' ');

        final orderId = await db.insert('orders', {
          'order_number': 'ORD-${1000 + i}',
          'customer_name': 'Walk-in Guest',
          'order_type': i % 2 == 0 ? 'DineIn' : 'QuickSale',
          'order_status': 'Completed',
          'payment_method': i % 3 == 0 ? 'Cash' : (i % 3 == 1 ? 'Card' : 'UPI'),
          'subtotal': 500.0 + (i * 120.0),
          'tax_amount': 25.0 + (i * 6.0),
          'discount_amount': 0.0,
          'grand_total': 525.0 + (i * 126.0),
          'created_at': dtStr,
          'updated_at': dtStr,
        });

        final item = sampleItems[i % sampleItems.length];
        await db.insert('order_items', {
          'order_id': orderId,
          'product_name': item['name'],
          'price': item['price'],
          'quantity': 2,
          'total': (item['price'] as double) * 2,
          'created_at': dtStr,
        });
      }

      return true;
    } catch (e) {
      debugPrint('[AnalyticsService] seedSampleData error: $e');
      return false;
    }
  }

  /// Calculates rounded percentages for Top 5 items relative to their combined sum,
  /// using Largest Remainder Method (Hamilton method) to ensure the total sum equals EXACTLY 100%.
  List<Map<String, dynamic>> _computeTop5Percentages(
    List<Map<String, dynamic>> rawTop5,
    String valueKey,
  ) {
    if (rawTop5.isEmpty) return [];

    final items = rawTop5.map((item) => Map<String, dynamic>.from(item)).toList();
    final totalVal = items.fold<double>(
      0.0,
      (sum, item) => sum + ((item[valueKey] as num?)?.toDouble() ?? 0.0),
    );

    if (totalVal <= 0) {
      for (final item in items) {
        item['percentage'] = 0.0;
        item['percentage_contribution'] = 0.0;
      }
      return items;
    }

    final rawPcts = <double>[];
    final floorPcts = <int>[];
    final remainders = <double>[];

    for (int i = 0; i < items.length; i++) {
      final val = (items[i][valueKey] as num?)?.toDouble() ?? 0.0;
      final rawPct = (val / totalVal) * 100.0;
      final floorPct = rawPct.floor();
      rawPcts.add(rawPct);
      floorPcts.add(floorPct);
      remainders.add(rawPct - floorPct);
    }

    int currentSum = floorPcts.fold<int>(0, (sum, p) => sum + p);
    int shortfall = 100 - currentSum;

    final indices = List<int>.generate(items.length, (i) => i);
    indices.sort((a, b) => remainders[b].compareTo(remainders[a]));

    for (int i = 0; i < shortfall && i < indices.length; i++) {
      floorPcts[indices[i]] += 1;
    }

    for (int i = 0; i < items.length; i++) {
      final finalPct = floorPcts[i].toDouble();
      items[i]['percentage'] = finalPct;
      items[i]['percentage_contribution'] = finalPct;
    }

    return items;
  }
}

