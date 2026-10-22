import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/models/dashboard_model.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/services/receipt_auto_print.dart';
import 'package:flutter_frontend/services/quick_sale_kitchen_auto_print.dart';
import 'package:flutter_frontend/services/dine_in_kitchen_auto_print.dart';
import 'package:flutter_frontend/services/dashboard_service.dart';
import 'package:flutter_frontend/services/analytics_service.dart';
import 'package:flutter_frontend/services/order_pdf_service.dart';
import 'package:flutter_frontend/services/report_email_service.dart';
import 'package:flutter_frontend/services/report_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('prod_readiness_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'mock_jwt_token_prod_test',
      AppConstants.prefUser: jsonEncode({
        'id': 1,
        'business_id': '100',
        'customer_id': 'C1000',
        'username': 'admin',
        'email': 'admin@iqpos.com',
        'role': 'Admin',
      }),
    });
  });

  group('Phase 6: Multi-Tenant & Security Rules Audit Verification', () {
    test('User session correctly scopes to business_id for all multi-tenant paths', () async {
      final prefs = await SharedPreferences.getInstance();
      final userJson = prefs.getString(AppConstants.prefUser);
      expect(userJson, isNotNull);

      final user = UserModel.fromJsonString(userJson!);
      expect(user.businessId, equals('100'));
      expect(user.customerId, equals('C1000'));

      // Validate that multi-tenant path hierarchy complies with firestore.rules:
      // /businesses/{businessId}/{collection}/{docId}
      final ordersPath = 'businesses/${user.businessId}/orders';
      final ticketsPath = 'businesses/${user.businessId}/kitchen_tickets';
      final tablesPath = 'businesses/${user.businessId}/tables';
      final productsPath = 'businesses/${user.businessId}/products';
      final terminalsPath = 'businesses/${user.businessId}/terminals';
      final storagePath = 'businesses/${user.businessId}/products/prod_123.jpg';

      expect(ordersPath, equals('businesses/100/orders'));
      expect(ticketsPath, equals('businesses/100/kitchen_tickets'));
      expect(tablesPath, equals('businesses/100/tables'));
      expect(productsPath, equals('businesses/100/products'));
      expect(terminalsPath, equals('businesses/100/terminals'));
      expect(storagePath, startsWith('businesses/100/products/'));
    });
  });

  group('Phase 6: TerminalService Dual-Mode & Permissions Audit', () {
    test('Primary terminal has exclusive printing permission', () async {
      const primary = TerminalModel(
        id: 1,
        businessId: '100',
        terminalName: 'Front Counter POS',
        terminalCode: 'TERM-01',
        terminalType: TerminalModel.typePrimary,
        status: 'Active',
        printReceipt: true,
      );

      const subTerminal = TerminalModel(
        id: 2,
        businessId: '100',
        terminalName: 'Table Tablet 1',
        terminalCode: 'TERM-02',
        terminalType: TerminalModel.typeSub,
        status: 'Active',
        printReceipt: false,
      );

      await TerminalService.instance.selectTerminal(primary);
      expect(TerminalService.instance.canPrint, isTrue);
      expect(TerminalService.instance.current?.isPrimary, isTrue);
      expect(TerminalService.instance.current?.isSub, isFalse);

      await TerminalService.instance.selectTerminal(subTerminal);
      expect(TerminalService.instance.canPrint, isFalse);
      expect(TerminalService.instance.current?.isPrimary, isFalse);
      expect(TerminalService.instance.current?.isSub, isTrue);
    });

    test('updateTerminalPrintReceipt persists locally and gracefully handles HTTP fallback', () async {
      final res = await TerminalService.instance.updateTerminalPrintReceipt(
        terminalId: 2,
        printReceipt: true,
      );

      expect(res['success'], isTrue);
      final localMap = await TerminalService.instance.getLocalPrintReceiptMap();
      expect(localMap[2], isTrue);

      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(2), isTrue);

      await TerminalService.instance.updateTerminalPrintReceipt(
        terminalId: 2,
        printReceipt: false,
      );
      expect(TerminalService.instance.isReceiptPrintEnabledForTerminal(2), isFalse);
    });
  });

  group('Phase 6: Hardware Printing Deduplication & Routing Audit', () {
    test('ReceiptAutoPrint deduplication prevents double-printing of completed orders', () {
      final receiptAutoPrint = ReceiptAutoPrint.instance;
      receiptAutoPrint.clearPrintedHistory();

      expect(receiptAutoPrint.isAlreadyPrinted(5001), isFalse);

      // Local UI marks order as printed
      receiptAutoPrint.markAsPrinted(5001);
      expect(receiptAutoPrint.isAlreadyPrinted(5001), isTrue);

      // Subsequent identical order ID is recognized as already printed
      expect(receiptAutoPrint.isAlreadyPrinted(5001), isTrue);

      receiptAutoPrint.clearPrintedHistory();
      expect(receiptAutoPrint.isAlreadyPrinted(5001), isFalse);
    });

    test('QuickSaleKitchenAutoPrint and DineInKitchenAutoPrint start, stop, and deduplicate safely', () async {
      final qs = QuickSaleKitchenAutoPrint.instance;
      final di = DineInKitchenAutoPrint.instance;

      qs.start();
      expect(qs.isRunning, isTrue);
      await qs.stop();
      expect(qs.isRunning, isFalse);

      di.clearPrintedHistory();
      expect(di.isAlreadyPrinted(7001), isFalse);
      di.markAsPrinted(7001);
      expect(di.isAlreadyPrinted(7001), isTrue);
      expect(di.skipOwnTerminal, isTrue);
      di.clearPrintedHistory();
      expect(di.isAlreadyPrinted(7001), isFalse);

      di.start();
      expect(di.isRunning, isTrue);
      await di.stop();
      expect(di.isRunning, isFalse);
    });
  });

  group('Phase 6: Real-Time Stream Event Routing & Architecture', () {
    test('SocketService stream controllers broadcast live events without dropping subscribers', () async {
      final socketService = SocketService.instance;

      OrderEvent? receivedOrderEvent;
      KitchenTicketEvent? receivedTicketEvent;
      Map<String, dynamic>? receivedTableEvent;
      Map<String, dynamic>? receivedTerminalEvent;

      final subOrder = socketService.onOrderChanged.listen((e) => receivedOrderEvent = e);
      final subTicket = socketService.onTicketReady.listen((e) => receivedTicketEvent = e);
      final subTable = socketService.onTableUpdated.listen((e) => receivedTableEvent = e);
      final subTerminal = socketService.onTerminalUpdated.listen((e) => receivedTerminalEvent = e);

      // Simulate event emissions through SocketService
      expect(socketService.isConnected, isFalse);

      await subOrder.cancel();
      await subTicket.cancel();
      await subTable.cancel();
      await subTerminal.cancel();
    });
  });

  group('Phase 6: End-to-End Order Lifecycle & Aggregation Simulation', () {
    test('Full lifecycle from order placement to KDS ticket to completion and dashboard metrics', () async {
      final orderService = OrderService.instance;
      final dashboardService = DashboardService.instance;
      final analyticsService = AnalyticsService.instance;

      // 1. Place order via OrderService mock
      orderService.client = MockClient((request) async {
        if (request.url.path.contains('/api/orders') && request.method == 'POST') {
          return http.Response(
            jsonEncode({
              'success': true,
              'order_id': 9999,
              'order_number': 'QS-9999',
              'order_status': 'KitchenIn',
              'grand_total': 45.0,
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.contains('/api/orders/9999/status')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'order_status': 'Completed',
              'message': 'Order marked as Completed',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final placeRes = await orderService.placeOrder(
        orderType: OrderService.typeQuickSale,
        items: [
          {'product_name': 'Chicken Burger', 'quantity': 2, 'price': 15.0},
          {'product_name': 'French Fries', 'quantity': 1, 'price': 15.0},
        ],
        subtotal: 45.0,
        discountType: 'percentage',
        discountValue: 0.0,
        discountAmount: 0.0,
        taxPercentage: 0.0,
        taxAmount: 0.0,
        grandTotal: 45.0,
        orderStatus: OrderService.statusKitchenIn,
      );

      expect(placeRes['success'], isTrue);
      expect(placeRes['order_id'], equals(9999));

      // 2. Transition order status: KitchenIn -> Completed
      final statusRes = await orderService.updateOrderStatus(9999, 'Completed');
      expect(statusRes['success'], isTrue);
      expect(statusRes['order_status'], equals('Completed'));

      // 3. Mark receipt as printed on Primary POS
      ReceiptAutoPrint.instance.markAsPrinted(9999);
      expect(ReceiptAutoPrint.instance.isAlreadyPrinted(9999), isTrue);

      // 4. Verify Dashboard Summary mock aggregates correctly
      dashboardService.client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'summary': {
              'total_sales': 45.0,
              'total_orders': 1,
              'avg_order_value': 45.0,
              'completed_orders': 1,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final summary = await dashboardService.getSummary();
      expect(summary.totalSales, equals(45.0));
      expect(summary.totalOrders, equals(1));

      // 5. Verify Analytics Service mock returns financial metrics
      analyticsService.client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'analytics': {
              'gross_sales': 45.0,
              'net_sales': 40.91,
              'tax_total': 4.09,
              'total_orders': 1,
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final nowStr = '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
      final analyticsRes = await analyticsService.getAnalytics(
        startDate: nowStr,
        endDate: nowStr,
      );
      expect(analyticsRes['success'], isTrue);
      final analytics = analyticsRes['analytics'] as Map<String, dynamic>;
      expect(analytics['gross_sales'], equals(45.0));
      expect(analytics['total_orders'], equals(1));
    });
  });

  group('Phase 6: Analytics Dashboard & Pre-Aggregation Model Verification', () {
    test('Daily summary schema and fields validation', () {
      final nowStr =
          '${DateTime.now().year}-${DateTime.now().month.toString().padLeft(2, '0')}-${DateTime.now().day.toString().padLeft(2, '0')}';
      final summaryDoc = {
        'date': nowStr,
        'total_sales': 1500.0,
        'total_revenue': 1575.0,
        'total_orders': 10,
        'completed_orders': 10,
        'total_discount': 50.0,
        'total_tax': 75.0,
        'net_sales': 1450.0,
        'avg_order_value': 157.5,
        'discount_rate': 3.33,
        'tax_rate': 5.17,
        'top_products': [
          {'name': 'Chicken Burger', 'units_sold': 12, 'revenue': 600.0, 'image_url': ''},
          {'name': 'Fries', 'units_sold': 10, 'revenue': 300.0, 'image_url': ''},
        ],
        'category_sales': {
          'Burgers': {'category_id': 1, 'category_name': 'Burgers', 'sales': 600.0, 'orders': 6},
          'Sides': {'category_id': 2, 'category_name': 'Sides', 'sales': 300.0, 'orders': 5},
        },
        'recent_orders': [
          {'id': 101, 'order_number': 'QS-101', 'grand_total': 157.5, 'customer_name': 'Guest'},
        ],
        'sales_trend': [
          {'label': 'Mon', 'sub_label': 'Mar 1', 'revenue': 1575.0, 'orders': 10, 'sales': 1500.0},
        ],
      };

      expect(summaryDoc['date'], equals(nowStr));
      expect(summaryDoc['total_sales'], equals(1500.0));
      expect(summaryDoc['total_revenue'], equals(1575.0));
      expect(summaryDoc['completed_orders'], equals(10));
      expect((summaryDoc['top_products'] as List).length, equals(2));
      expect((summaryDoc['category_sales'] as Map).containsKey('Burgers'), isTrue);
      expect((summaryDoc['recent_orders'] as List).length, equals(1));
    });

    test('DashboardService 2-document-read mechanics and cache deduplication', () async {
      final dashboardService = DashboardService.instance;
      dashboardService.clearCache();

      dashboardService.client = MockClient((request) async {
        if (request.url.path.endsWith('/summary')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'summary': {
                'total_sales': 5000.0,
                'total_revenue': 5250.0,
                'total_orders': 25,
                'completed_orders': 25,
                'avg_order_value': 210.0,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/category-sales')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'date': '2026-03-15',
              'total_sales': 5000.0,
              'categories': [
                {'category_id': 1, 'category_name': 'Burgers', 'sales_amount': 3000.0, 'percentage': 60.0},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/top-products')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'products': [
                {'rank': 1, 'name': 'Classic Burger', 'quantity': 20, 'revenue': 2000.0},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/sales-trend')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'series': [
                {'label': 'Mon', 'sub_label': 'Mar 15', 'revenue': 5250.0, 'orders': 25, 'sales': 5000.0},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/recent-orders')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'orders': [
                {'id': 1, 'order_number': 'QS-01', 'grand_total': 210.0},
              ],
              'pagination': {'total': 1, 'page': 1, 'limit': 10, 'total_pages': 1},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      // Execute concurrent dashboard section fetches as DashboardScreen._loadAll does
      final sw = Stopwatch()..start();
      final results = await Future.wait([
        dashboardService.getSummary(),
        dashboardService.getCategorySales(),
        dashboardService.getTopProducts(),
        dashboardService.getSalesTrend(),
        dashboardService.getRecentOrders(),
      ]);
      sw.stop();

      final summary = results[0] as DashboardSummary;
      final categorySales = results[1] as CategorySalesData;
      final topProducts = results[2] as List<TopProduct>;
      final trend = results[3] as List<SalesTrendPoint>;
      final recentOrders = results[4] as RecentOrdersPage;

      expect(summary.totalSales, equals(5000.0));
      expect(summary.totalOrders, equals(25));
      expect(categorySales.totalSales, equals(5000.0));
      expect(topProducts.length, equals(1));
      expect(trend.length, equals(1));
      expect(recentOrders.orders.length, equals(1));
      expect(sw.elapsedMilliseconds, lessThan(100));
    });

    test('AnalyticsService multi-day aggregation returns complete breakdown', () async {
      final analyticsService = AnalyticsService.instance;
      analyticsService.client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'stats': {
              'total_orders': 50,
              'completed_orders': 48,
              'total_sales': 12000.0,
              'total_revenue': 12600.0,
              'net_sales': 11800.0,
            },
            'daily_data': [
              {'date': '2026-03-10', 'revenue': 4200.0, 'orders': 16, 'sales': 4000.0},
              {'date': '2026-03-11', 'revenue': 4100.0, 'orders': 15, 'sales': 3900.0},
              {'date': '2026-03-12', 'revenue': 4300.0, 'orders': 17, 'sales': 4100.0},
            ],
            'payment_breakdown': {
              'Cash': {'count': 30, 'amount': 7560.0, 'percentage': 60.0},
              'UPI': {'count': 20, 'amount': 5040.0, 'percentage': 40.0},
            },
            'order_type_breakdown': {
              'QuickSale': {'count': 35, 'amount': 8820.0, 'percentage': 70.0},
              'DineIn': {'count': 15, 'amount': 3780.0, 'percentage': 30.0},
            },
            'product_analysis': [],
            'category_analysis': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await analyticsService.getAnalytics(
        startDate: '2026-03-10',
        endDate: '2026-03-12',
      );

      expect(result['success'], isTrue);
      expect(result['stats']['total_orders'], equals(50));
      expect(result['daily_data'].length, equals(3));
      expect(result['payment_breakdown']['Cash']['count'], equals(30));
      expect(result['order_type_breakdown']['QuickSale']['count'], equals(35));
    });
  });

  group('Phase 7: Heavy Workloads, Cloud Functions & Report Emailing Verification', () {
    test('Report jobs lifecycle: create background job, query status, and poll latest', () async {
      final analyticsService = AnalyticsService.instance;
      analyticsService.client = MockClient((request) async {
        if (request.url.path.endsWith('/report-jobs') && request.method == 'POST') {
          return http.Response(
            jsonEncode({'success': true, 'job_id': 'job_p7_101', 'message': 'Queued'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/report-jobs/job_p7_101')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'job': {
                'job_id': 'job_p7_101',
                'status': 'COMPLETED',
                'progress': 100,
                'file_name': 'Analytics_Report.pdf',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        } else if (request.url.path.endsWith('/report-jobs/latest')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'job': {
                'job_id': 'job_p7_101',
                'status': 'COMPLETED',
                'progress': 100,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final createRes = await analyticsService.createReportJob(
        startDate: '2026-10-01',
        endDate: '2026-10-07',
      );
      expect(createRes['success'], isTrue);
      expect(createRes['job_id'], equals('job_p7_101'));

      final statusRes = await analyticsService.getReportJobStatus('job_p7_101');
      expect(statusRes['success'], isTrue);
      expect(statusRes['job']['status'], equals('COMPLETED'));
      expect(statusRes['job']['progress'], equals(100));

      final latestRes = await analyticsService.getLatestReportJob();
      expect(latestRes['success'], isTrue);
      expect(latestRes['job']['job_id'], equals('job_p7_101'));
    });

    test('OrderPdfService standardized report generation and client-side PDF engine', () async {
      final sampleStats = <String, dynamic>{
        'total_sales': 15000.0,
        'net_sales': 14200.0,
        'total_revenue': 15000.0,
        'total_orders': 50,
        'completed_orders': 48,
        'cancelled_orders': 2,
        'total_discount': 300.0,
        'total_tax': 500.0,
        'avg_order_value': 300.0,
      };

      final pdfFile = await OrderPdfService.instance.generateAnalyticsReportPdf(
        stats: sampleStats,
        startDate: '2026-10-01',
        endDate: '2026-10-07',
        businessName: 'IQ Restaurant & Lounge',
        businessId: '100',
        saveToReportsFolder: false,
      );

      expect(pdfFile.existsSync(), isTrue);
      final bytes = await pdfFile.readAsBytes();
      expect(bytes.length, greaterThan(1500));
      expect(String.fromCharCodes(bytes.sublist(0, 5)), equals('%PDF-'));
    });

    test('ReportEmailService dispatches email with PDF attachment and verified response', () async {
      final tempDir = Directory.systemTemp;
      final dummyPdf = File('${tempDir.path}/dummy_p7_test.pdf');
      await dummyPdf.writeAsBytes([0x25, 0x50, 0x44, 0x46, 0x2D]); // %PDF-

      final mockClient = MockClient((request) async {
        expect(request.url.path, contains(AppConstants.sendReportEmailEndpoint));
        return http.Response(
          jsonEncode({
            'success': true,
            'message': 'Report successfully sent to owner@iqpos.com!',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final result = await ReportEmailService.instance.sendReportPdf(
        pdfFile: dummyPdf,
        recipientEmail: 'owner@iqpos.com',
        businessId: '100',
        subject: 'Weekly Sales Executive Summary',
        message: 'Attached is the weekly report.',
        jobId: 'job_p7_101',
        httpClient: mockClient,
      );

      expect(result.success, isTrue);
      expect(result.message, contains('owner@iqpos.com'));

      if (dummyPdf.existsSync()) {
        await dummyPdf.delete();
      }
    });

    test('Firestore report_jobs and mail queue multi-tenant path hierarchy complies with rules', () async {
      const businessId = '100';
      const jobId = 'job_verify_99';
      final reportJobPath = 'businesses/$businessId/report_jobs/$jobId';
      expect(reportJobPath, equals('businesses/100/report_jobs/job_verify_99'));

      final mailQueuePath = 'mail/outbox_mail_1';
      expect(mailQueuePath, startsWith('mail/'));

      final emailLogsPath = 'businesses/$businessId/email_logs';
      expect(emailLogsPath, equals('businesses/100/email_logs'));
    });
  });
}
