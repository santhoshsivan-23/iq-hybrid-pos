import 'package:flutter/foundation.dart';
import '../data/database_service.dart';
import '../models/dashboard_model.dart';

class DashboardException implements Exception {
  final String message;
  const DashboardException(this.message);

  @override
  String toString() => message;
}

class RecentOrdersPage {
  final List<RecentOrder> orders;
  final PaginationMeta pagination;

  const RecentOrdersPage({required this.orders, required this.pagination});
}

class DashboardService {
  DashboardService._();
  static final DashboardService instance = DashboardService._();

  // ── Summary metrics directly from SQLite ────────────────────
  Future<DashboardSummary> getSummary({String? date}) async {
    try {
      final db = DatabaseService.instance.db;
      final targetDate = date ?? DateTime.now().toIso8601String().substring(0, 10);

      // Today's total sales
      final salesRes = await db.rawQuery('''
        SELECT COALESCE(SUM(grand_total), 0) AS total_sales,
               COALESCE(SUM(subtotal), 0) AS gross_sales,
               COALESCE(SUM(tax_amount), 0) AS total_tax,
               COALESCE(SUM(discount_amount), 0) AS total_discount,
               COALESCE(AVG(grand_total), 0) AS avg_order_value,
               COUNT(*) AS total_orders,
               COALESCE(SUM(CASE WHEN order_status = 'Completed' THEN 1 ELSE 0 END), 0) AS completed_orders
        FROM orders
        WHERE order_status != 'Cancelled' AND created_at LIKE '$targetDate%'
      ''');

      final row = salesRes.first;
      final totalSales = (row['total_sales'] as num?)?.toDouble() ?? 0.0;
      final totalOrders = (row['total_orders'] as num?)?.toInt() ?? 0;
      final completedOrders = (row['completed_orders'] as num?)?.toInt() ?? 0;
      final avgOrderValue = (row['avg_order_value'] as num?)?.toDouble() ?? 0.0;
      final totalDiscount = (row['total_discount'] as num?)?.toDouble() ?? 0.0;
      final totalTax = (row['total_tax'] as num?)?.toDouble() ?? 0.0;

      return DashboardSummary(
        date: targetDate,
        totalSales: totalSales,
        totalOrders: totalOrders,
        completedOrders: completedOrders,
        totalRevenue: totalSales,
        avgOrderValue: avgOrderValue,
        totalDiscount: totalDiscount,
        totalTax: totalTax,
        netSales: totalSales - totalTax,
      );
    } catch (e) {
      debugPrint('[DashboardService] getSummary error: $e');
      return const DashboardSummary();
    }
  }

  // ── Sales trend directly from SQLite ─────────────────────────
  Future<List<SalesTrendPoint>> getSalesTrend({
    String mode = 'daily',
    int points = 7,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final now = DateTime.now();
      final series = <SalesTrendPoint>[];

      for (int i = points - 1; i >= 0; i--) {
        final d = now.subtract(Duration(days: i));
        final dayStr = d.toIso8601String().substring(0, 10);

        final res = await db.rawQuery('''
          SELECT COALESCE(SUM(grand_total), 0) AS revenue,
                 COUNT(*) AS count
          FROM orders
          WHERE order_status != 'Cancelled' AND created_at LIKE '$dayStr%'
        ''');

        final rev = (res.first['revenue'] as num?)?.toDouble() ?? 0.0;
        final cnt = (res.first['count'] as num?)?.toInt() ?? 0;

        series.add(SalesTrendPoint(
          label: '${d.day}/${d.month}',
          startDate: dayStr,
          revenue: rev,
          orders: cnt,
        ));
      }

      return series;
    } catch (e) {
      debugPrint('[DashboardService] getSalesTrend error: $e');
      return [];
    }
  }

  // ── Top Products ─────────────────────────────────────────────
  Future<List<TopProduct>> getTopProducts({
    int limit = 5,
    String period = 'today',
  }) async {
    try {
      final db = DatabaseService.instance.db;

      final rows = await db.rawQuery('''
        SELECT oi.product_id,
               oi.product_name AS name,
               COALESCE(SUM(oi.quantity), 0) AS quantity,
               COALESCE(SUM(oi.total), 0) AS revenue
        FROM order_items oi
        JOIN orders o ON oi.order_id = o.id
        WHERE o.order_status != 'Cancelled'
        GROUP BY oi.product_name
        ORDER BY quantity DESC
        LIMIT $limit
      ''');

      int rank = 1;
      return rows.map((r) => TopProduct(
        rank: rank++,
        name: r['name'] as String? ?? 'Product',
        quantity: (r['quantity'] as num?)?.toInt() ?? 0,
        revenue: (r['revenue'] as num?)?.toDouble() ?? 0.0,
      )).toList();
    } catch (e) {
      debugPrint('[DashboardService] getTopProducts error: $e');
      return [];
    }
  }

  // ── Recent Orders ────────────────────────────────────────────
  Future<RecentOrdersPage> getRecentOrders({
    int page = 1,
    int limit = 10,
    String? status,
  }) async {
    try {
      final db = DatabaseService.instance.db;
      final offset = (page - 1) * limit;
      final whereClause = (status != null && status.isNotEmpty) ? 'WHERE order_status = ?' : '';
      final whereArgs = (status != null && status.isNotEmpty) ? [status] : null;

      final countRes = await db.rawQuery('SELECT COUNT(*) as cnt FROM orders $whereClause', whereArgs);
      final total = (countRes.first['cnt'] as int?) ?? 0;

      final rows = await db.rawQuery('''
        SELECT id, order_number, customer_name, payment_method, grand_total, order_status, created_at
        FROM orders
        $whereClause
        ORDER BY id DESC
        LIMIT $limit OFFSET $offset
      ''', whereArgs);

      final orders = rows.map((r) => RecentOrder.fromJson(r)).toList();
      final totalPages = (total / limit).ceil();

      return RecentOrdersPage(
        orders: orders,
        pagination: PaginationMeta(
          page: page,
          limit: limit,
          total: total,
          totalPages: totalPages > 0 ? totalPages : 1,
        ),
      );
    } catch (e) {
      debugPrint('[DashboardService] getRecentOrders error: $e');
      return RecentOrdersPage(
        orders: [],
        pagination: PaginationMeta(page: 1, limit: limit, total: 0, totalPages: 1),
      );
    }
  }
}
