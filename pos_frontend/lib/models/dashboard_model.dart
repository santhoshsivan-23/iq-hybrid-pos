import '../constants/app_constants.dart';

// ══════════════════════════════════════════════════════
//  DASHBOARD MODELS
//  Mirrors the payloads served by /api/dashboard/*.
// ══════════════════════════════════════════════════════

/// Every metric behind the dashboard's summary cards, plus the previous-day
/// figures the trend badges compare against.
class DashboardSummary {
  final String date;

  final double totalSales;
  final int totalOrders;
  final int completedOrders;
  final double totalRevenue;
  final double avgOrderValue;
  final double totalDiscount;
  final double totalTax;
  final double netSales;

  /// Discount as a share of gross sales (%).
  final double discountRate;

  /// Blended tax rate actually applied (%).
  final double taxRate;

  final TopProduct? topProduct;

  // Previous-day values, for "Prev: $x" sub-labels.
  final double prevAvgOrderValue;
  final int prevTotalOrders;

  // Percentage change vs the previous day.
  final double salesGrowth;
  final double revenueGrowth;
  final double ordersGrowth;
  final double netSalesGrowth;

  const DashboardSummary({
    this.date = '',
    this.totalSales = 0,
    this.totalOrders = 0,
    this.completedOrders = 0,
    this.totalRevenue = 0,
    this.avgOrderValue = 0,
    this.totalDiscount = 0,
    this.totalTax = 0,
    this.netSales = 0,
    this.discountRate = 0,
    this.taxRate = 0,
    this.topProduct,
    this.prevAvgOrderValue = 0,
    this.prevTotalOrders = 0,
    this.salesGrowth = 0,
    this.revenueGrowth = 0,
    this.ordersGrowth = 0,
    this.netSalesGrowth = 0,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    final summary = (json['summary'] as Map?)?.cast<String, dynamic>() ?? const {};
    final previous = (json['previous'] as Map?)?.cast<String, dynamic>() ?? const {};
    final growth = (json['growth'] as Map?)?.cast<String, dynamic>() ?? const {};
    final top = (summary['top_product'] as Map?)?.cast<String, dynamic>();

    return DashboardSummary(
      date: json['date'] as String? ?? '',
      totalSales: AppConstants.parseDouble(summary['total_sales']),
      totalOrders: AppConstants.parseInt(summary['total_orders']),
      completedOrders: AppConstants.parseInt(summary['completed_orders']),
      totalRevenue: AppConstants.parseDouble(summary['total_revenue']),
      avgOrderValue: AppConstants.parseDouble(summary['avg_order_value']),
      totalDiscount: AppConstants.parseDouble(summary['total_discount']),
      totalTax: AppConstants.parseDouble(summary['total_tax']),
      netSales: AppConstants.parseDouble(summary['net_sales']),
      discountRate: AppConstants.parseDouble(summary['discount_rate']),
      taxRate: AppConstants.parseDouble(summary['tax_rate']),
      topProduct: top != null ? TopProduct.fromJson(top) : null,
      prevAvgOrderValue: AppConstants.parseDouble(previous['avg_order_value']),
      prevTotalOrders: AppConstants.parseInt(previous['total_orders']),
      salesGrowth: AppConstants.parseDouble(growth['sales']),
      revenueGrowth: AppConstants.parseDouble(growth['revenue']),
      ordersGrowth: AppConstants.parseDouble(growth['orders']),
      netSalesGrowth: AppConstants.parseDouble(growth['net_sales']),
    );
  }

  /// True when the day has no activity at all — drives the empty state.
  bool get isEmpty => totalOrders == 0 && totalRevenue == 0;
}

/// One point on the revenue chart (a day in Daily mode, a week in Weekly mode).
class SalesTrendPoint {
  final String label;
  final String subLabel;
  final String startDate;
  final String endDate;
  final int orders;
  final double revenue;
  final double sales;

  const SalesTrendPoint({
    required this.label,
    this.subLabel = '',
    this.startDate = '',
    this.endDate = '',
    this.orders = 0,
    this.revenue = 0,
    this.sales = 0,
  });

  factory SalesTrendPoint.fromJson(Map<String, dynamic> json) {
    return SalesTrendPoint(
      label: json['label'] as String? ?? '',
      subLabel: json['sub_label'] as String? ?? '',
      startDate: json['start_date'] as String? ?? '',
      endDate: json['end_date'] as String? ?? '',
      orders: AppConstants.parseInt(json['orders']),
      revenue: AppConstants.parseDouble(json['revenue']),
      sales: AppConstants.parseDouble(json['sales']),
    );
  }
}

/// A row in the Top Selling list, and the payload of the Top Product card.
class TopProduct {
  final int rank;
  final String name;
  final String? imageUrl;
  final int quantity;
  final double revenue;
  final double growth;

  const TopProduct({
    this.rank = 1,
    required this.name,
    this.imageUrl,
    this.quantity = 0,
    this.revenue = 0,
    this.growth = 0,
  });

  factory TopProduct.fromJson(Map<String, dynamic> json) {
    return TopProduct(
      rank: AppConstants.parseInt(json['rank'], 1),
      name: json['product_name'] as String? ?? 'Unknown',
      imageUrl: (json['image_url'] as String?)?.trim().isEmpty ?? true
          ? null
          : json['image_url'] as String,
      quantity: AppConstants.parseInt(json['quantity']),
      revenue: AppConstants.parseDouble(json['revenue']),
      growth: AppConstants.parseDouble(json['growth']),
    );
  }
}

/// A row in the Recent Orders table.
class RecentOrder {
  final int id;
  final String orderNumber;
  final String customerName;
  final String? tableName;
  final String orderType;
  final double grandTotal;
  final String paymentMethod;
  final String orderStatus;
  final String? createdAt;

  const RecentOrder({
    required this.id,
    required this.orderNumber,
    this.customerName = 'Walk-in Customer',
    this.tableName,
    this.orderType = 'QuickSale',
    this.grandTotal = 0,
    this.paymentMethod = 'Cash',
    this.orderStatus = 'Pending',
    this.createdAt,
  });

  factory RecentOrder.fromJson(Map<String, dynamic> json) {
    return RecentOrder(
      id: AppConstants.parseInt(json['id']),
      orderNumber: json['order_number'] as String? ?? 'ORD-0000',
      customerName: json['customer_name'] as String? ?? 'Walk-in Customer',
      tableName: json['table_name'] as String?,
      orderType: json['order_type'] as String? ?? 'QuickSale',
      grandTotal: AppConstants.parseDouble(json['grand_total']),
      paymentMethod: json['payment_method'] as String? ?? 'Cash',
      orderStatus: json['order_status'] as String? ?? 'Pending',
      createdAt: json['created_at'] as String?,
    );
  }
}

/// Server-side pagination metadata returned alongside a page of rows.
class PaginationMeta {
  final int total;
  final int page;
  final int limit;
  final int totalPages;

  const PaginationMeta({
    this.total = 0,
    this.page = 1,
    this.limit = 10,
    this.totalPages = 1,
  });

  factory PaginationMeta.fromJson(Map<String, dynamic> json) {
    return PaginationMeta(
      total: AppConstants.parseInt(json['total']),
      page: AppConstants.parseInt(json['page'], 1),
      limit: AppConstants.parseInt(json['limit'], 10),
      totalPages: AppConstants.parseInt(json['totalPages'], 1),
    );
  }

  /// 1-based index of the first row on this page (0 when there are no rows).
  int get firstRow => total == 0 ? 0 : ((page - 1) * limit) + 1;

  /// 1-based index of the last row on this page.
  int get lastRow => total == 0 ? 0 : (((page - 1) * limit) + limit).clamp(0, total);
}
