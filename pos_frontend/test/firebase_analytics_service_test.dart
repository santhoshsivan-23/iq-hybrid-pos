import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/models/dashboard_model.dart';
import 'package:flutter_frontend/services/dashboard_service.dart';
import 'package:flutter_frontend/services/analytics_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 5: DashboardModel Tests', () {
    test('DashboardSummary parses JSON summary, growth, and previous metrics correctly', () {
      final json = {
        'date': '2026-03-15',
        'summary': {
          'total_sales': 12500.50,
          'total_orders': 45,
          'completed_orders': 42,
          'total_revenue': 13125.50,
          'avg_order_value': 312.51,
          'total_discount': 250.0,
          'total_tax': 875.0,
          'net_sales': 12250.50,
          'discount_rate': 2.0,
          'tax_rate': 7.14,
          'top_product': {
            'rank': 1,
            'product_name': 'Chicken Biryani',
            'quantity': 28,
            'revenue': 5600.0,
            'growth': 15.5,
          },
        },
        'previous': {
          'avg_order_value': 295.0,
          'total_orders': 40,
        },
        'growth': {
          'sales': 12.5,
          'revenue': 14.2,
          'orders': 5.0,
          'net_sales': 11.8,
        },
      };

      final summary = DashboardSummary.fromJson(json);

      expect(summary.date, equals('2026-03-15'));
      expect(summary.totalSales, equals(12500.50));
      expect(summary.totalOrders, equals(45));
      expect(summary.completedOrders, equals(42));
      expect(summary.totalRevenue, equals(13125.50));
      expect(summary.avgOrderValue, equals(312.51));
      expect(summary.totalDiscount, equals(250.0));
      expect(summary.totalTax, equals(875.0));
      expect(summary.netSales, equals(12250.50));
      expect(summary.topProduct, isNotNull);
      expect(summary.topProduct!.name, equals('Chicken Biryani'));
      expect(summary.topProduct!.quantity, equals(28));
      expect(summary.prevTotalOrders, equals(40));
      expect(summary.revenueGrowth, equals(14.2));
      expect(summary.isEmpty, isFalse);
    });

    test('SalesTrendPoint parses label, dates, and series numbers accurately', () {
      final json = {
        'label': 'Fri',
        'sub_label': 'Mar 13',
        'start_date': '2026-03-13',
        'end_date': '2026-03-13',
        'orders': 38,
        'revenue': 9450.0,
        'sales': 9000.0,
      };

      final point = SalesTrendPoint.fromJson(json);

      expect(point.label, equals('Fri'));
      expect(point.subLabel, equals('Mar 13'));
      expect(point.startDate, equals('2026-03-13'));
      expect(point.orders, equals(38));
      expect(point.revenue, equals(9450.0));
      expect(point.sales, equals(9000.0));
    });

    test('RecentOrder parses order details and handles Walk-in customer default', () {
      final json = {
        'id': 701,
        'order_number': 'QS-260315-701',
        'customer_name': 'Walk-in Customer',
        'order_type': 'QuickSale',
        'grand_total': 45.0,
        'payment_method': 'Cash',
        'order_status': 'Completed',
        'created_at': '2026-03-15T14:30:00.000Z',
      };

      final order = RecentOrder.fromJson(json);

      expect(order.id, equals(701));
      expect(order.orderNumber, equals('QS-260315-701'));
      expect(order.customerName, equals('Walk-in Customer'));
      expect(order.orderType, equals('QuickSale'));
      expect(order.grandTotal, equals(45.0));
      expect(order.paymentMethod, equals('Cash'));
      expect(order.orderStatus, equals('Completed'));
    });

    test('CategorySalesData parses categories share and calculates totals', () {
      final json = {
        'date': '2026-03-15',
        'total_sales': 15000.0,
        'categories': [
          {
            'category_id': 1,
            'category_name': 'Main Course',
            'sales_amount': 9000.0,
            'units_sold': 45,
            'orders_count': 30,
            'percentage': 60.0,
            'color': '#10B981',
          },
          {
            'category_id': 2,
            'category_name': 'Beverages',
            'sales_amount': 6000.0,
            'units_sold': 60,
            'orders_count': 35,
            'percentage': 40.0,
            'color': '#3B82F6',
          },
        ],
      };

      final catData = CategorySalesData.fromJson(json);

      expect(catData.date, equals('2026-03-15'));
      expect(catData.totalSales, equals(15000.0));
      expect(catData.categories.length, equals(2));
      expect(catData.categories[0].categoryName, equals('Main Course'));
      expect(catData.categories[0].percentage, equals(60.0));
      expect(catData.categories[1].categoryName, equals('Beverages'));
      expect(catData.isEmpty, isFalse);
    });
  });

  group('Phase 5: DashboardService HTTP Fallback Tests', () {
    late DashboardService service;

    setUp(() {
      service = DashboardService.instance;
    });

    test('getSummary queries summary endpoint and parses payload', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/dashboard/summary'));
        expect(request.url.queryParameters['date'], equals('2026-03-15'));

        return http.Response(
          jsonEncode({
            'success': true,
            'date': '2026-03-15',
            'summary': {
              'total_sales': 5000.0,
              'total_orders': 20,
              'completed_orders': 18,
              'total_revenue': 5250.0,
              'avg_order_value': 291.66,
              'total_discount': 100.0,
              'total_tax': 350.0,
              'net_sales': 4900.0,
              'discount_rate': 2.0,
              'tax_rate': 7.14,
            },
            'previous': {'avg_order_value': 280.0, 'total_orders': 18},
            'growth': {'sales': 5.0, 'revenue': 4.5, 'orders': 2.0, 'net_sales': 5.2},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final summary = await service.getSummary(date: '2026-03-15');

      expect(summary.date, equals('2026-03-15'));
      expect(summary.totalSales, equals(5000.0));
      expect(summary.totalOrders, equals(20));
      expect(summary.completedOrders, equals(18));
      expect(summary.totalRevenue, equals(5250.0));
    });

    test('getSalesTrend queries sales-trend endpoint with mode and points', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/dashboard/sales-trend'));
        expect(request.url.queryParameters['mode'], equals('daily'));
        expect(request.url.queryParameters['points'], equals('7'));

        return http.Response(
          jsonEncode({
            'success': true,
            'series': [
              {
                'label': 'Sun',
                'sub_label': 'Mar 15',
                'start_date': '2026-03-15',
                'end_date': '2026-03-15',
                'orders': 25,
                'revenue': 6200.0,
                'sales': 6000.0,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final series = await service.getSalesTrend(mode: 'daily', points: 7);

      expect(series.length, equals(1));
      expect(series.first.label, equals('Sun'));
      expect(series.first.revenue, equals(6200.0));
    });

    test('getTopProducts queries top products by period', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/dashboard/top-products'));
        expect(request.url.queryParameters['period'], equals('week'));
        expect(request.url.queryParameters['limit'], equals('5'));

        return http.Response(
          jsonEncode({
            'success': true,
            'products': [
              {
                'rank': 1,
                'product_name': 'Butter Naan',
                'quantity': 120,
                'revenue': 4800.0,
                'growth': 8.0,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final products = await service.getTopProducts(limit: 5, period: 'week');

      expect(products.length, equals(1));
      expect(products.first.name, equals('Butter Naan'));
      expect(products.first.quantity, equals(120));
    });

    test('getRecentOrders queries paginated recent orders', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/dashboard/recent-orders'));
        expect(request.url.queryParameters['page'], equals('1'));
        expect(request.url.queryParameters['limit'], equals('10'));

        return http.Response(
          jsonEncode({
            'success': true,
            'orders': [
              {
                'id': 550,
                'order_number': 'ORD-550',
                'grand_total': 75.0,
                'order_status': 'Completed',
              },
            ],
            'pagination': {
              'total': 1,
              'page': 1,
              'limit': 10,
              'totalPages': 1,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final page = await service.getRecentOrders(page: 1, limit: 10);

      expect(page.orders.length, equals(1));
      expect(page.orders.first.orderNumber, equals('ORD-550'));
      expect(page.pagination.total, equals(1));
    });

    test('getCategorySales queries category-sales endpoint', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/dashboard/category-sales'));
        return http.Response(
          jsonEncode({
            'success': true,
            'date': '2026-03-15',
            'total_sales': 8000.0,
            'categories': [
              {
                'category_id': 1,
                'category_name': 'Pizza',
                'sales_amount': 8000.0,
                'units_sold': 20,
                'orders_count': 15,
                'percentage': 100.0,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final catSales = await service.getCategorySales(date: '2026-03-15');

      expect(catSales.totalSales, equals(8000.0));
      expect(catSales.categories.first.categoryName, equals('Pizza'));
    });
  });

  group('Phase 5: AnalyticsService HTTP Fallback Tests', () {
    late AnalyticsService service;

    setUp(() {
      service = AnalyticsService.instance;
    });

    test('getAnalytics queries analytics endpoint with date range', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/analytics'));
        expect(request.url.queryParameters['start_date'], equals('2026-03-01'));
        expect(request.url.queryParameters['end_date'], equals('2026-03-07'));

        return http.Response(
          jsonEncode({
            'success': true,
            'stats': {
              'total_orders': 150,
              'completed_orders': 140,
              'pending_orders': 8,
              'cancelled_orders': 2,
              'total_revenue': 42000.0,
            },
            'daily_data': [
              {'date': '2026-03-01', 'revenue': 6000.0, 'orders': 20, 'sales': 5800.0},
            ],
            'payment_breakdown': {
              'Cash': {'count': 80, 'amount': 24000.0, 'percentage': 57.14},
              'UPI': {'count': 60, 'amount': 18000.0, 'percentage': 42.86},
            },
            'order_type_breakdown': {
              'QuickSale': {'count': 90, 'amount': 22000.0, 'percentage': 52.38},
              'DineIn': {'count': 50, 'amount': 20000.0, 'percentage': 47.62},
            },
            'product_analysis': [],
            'category_analysis': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.getAnalytics(
        startDate: '2026-03-01',
        endDate: '2026-03-07',
      );

      expect(result['success'], isTrue);
      expect(result['stats']['total_orders'], equals(150));
      expect(result['stats']['total_revenue'], equals(42000.0));
      expect(result['daily_data'].length, equals(1));
      expect(result['payment_breakdown']['Cash']['count'], equals(80));
    });

    test('getProductAnalysis queries product-analysis endpoint', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/analytics/product-analysis'));
        expect(request.url.queryParameters['from_date'], equals('2026-03-01'));
        expect(request.url.queryParameters['to_date'], equals('2026-03-07'));

        return http.Response(
          jsonEncode({
            'success': true,
            'summary': {
              'most_units_sold': {'product_name': 'Burger', 'units_sold': 50},
              'top_sales_value': {'product_name': 'Combo Platter', 'revenue': 8500.0},
            },
            'top_5_high_value': [
              {'product_name': 'Combo Platter', 'revenue': 8500.0},
            ],
            'top_5_most_sold': [
              {'product_name': 'Burger', 'units_sold': 50},
            ],
            'low_5': [],
            'daily_trend': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.getProductAnalysis(
        fromDate: '2026-03-01',
        toDate: '2026-03-07',
      );

      expect(result['success'], isTrue);
      expect(result['summary']['most_units_sold']['product_name'], equals('Burger'));
      expect(result['top_5_high_value'].length, equals(1));
    });

    test('getCategoryAnalysis queries category-analysis endpoint', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/analytics/category-analysis'));
        return http.Response(
          jsonEncode({
            'success': true,
            'summary': {
              'most_units_sold': {'category_name': 'Fast Food', 'units_sold': 100},
            },
            'top_5_high_value': [],
            'top_5_most_sold': [],
            'low_5': [],
            'daily_trend': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.getCategoryAnalysis(
        fromDate: '2026-03-01',
        toDate: '2026-03-07',
      );

      expect(result['success'], isTrue);
      expect(result['summary']['most_units_sold']['category_name'], equals('Fast Food'));
    });

    test('seedSampleData posts to seed endpoint', () async {
      service.client = MockClient((request) async {
        expect(request.url.path, contains('/api/analytics/seed'));
        expect(request.method, equals('POST'));

        return http.Response(
          jsonEncode({'success': true, 'message': 'Seeded'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await service.seedSampleData();
      expect(result['success'], isTrue);
      expect(result['message'], equals('Seeded'));
    });

    test('Report jobs lifecycle: create, poll status, download bytes', () async {
      service.client = MockClient((request) async {
        if (request.url.path.endsWith('/report-jobs')) {
          return http.Response(
            jsonEncode({'success': true, 'job_id': 'job_12345'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/report-jobs/job_12345')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'job': {'job_id': 'job_12345', 'status': 'COMPLETED', 'progress': 100},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/download')) {
          return http.Response.bytes(Uint8List.fromList([37, 80, 68, 70]), 200); // %PDF
        }
        return http.Response('Not Found', 404);
      });

      final createRes = await service.createReportJob(
        startDate: '2026-03-01',
        endDate: '2026-03-07',
      );
      expect(createRes['success'], isTrue);
      expect(createRes['job_id'], equals('job_12345'));

      final statusRes = await service.getReportJobStatus('job_12345');
      expect(statusRes['success'], isTrue);
      expect(statusRes['job']['status'], equals('COMPLETED'));

      final bytes = await service.downloadReportPdfBytes('job_12345');
      expect(bytes, isNotNull);
      expect(bytes!.length, equals(4));
    });
  });
}
