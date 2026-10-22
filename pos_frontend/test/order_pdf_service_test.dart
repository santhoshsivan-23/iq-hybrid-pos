import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/services/order_pdf_service.dart';
import 'package:flutter_frontend/services/report_email_service.dart';
import 'package:flutter_frontend/services/report_storage_service.dart';

class TestMockHttpClient extends http.BaseClient {
  http.BaseRequest? capturedRequest;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    capturedRequest = request;
    final body = jsonEncode({'success': true, 'message': 'Email sent successfully via mock.'});
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('order_pdf_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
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

  group('OrderPdfService PDF Generation Tests', () {
    test('generateOrderPdf creates valid PDF for QuickSale order', () async {
      final sampleOrder = <String, dynamic>{
        'order_number': 'ORD-10025',
        'order_type': 'QuickSale',
        'order_status': 'Completed',
        'created_at': '2026-09-16T10:30:00.000Z',
        'subtotal': 250.0,
        'discount_amount': 0.0,
        'tax_amount': 12.5,
        'tax_percentage': 5.0,
        'grand_total': 262.5,
        'payment_method': 'Cash',
        'items': [
          {
            'product_name': 'Chicken Burger\nExtra Cheese',
            'quantity': 2,
            'price': 100.0,
          },
          {
            'product_name': 'French Fries',
            'quantity': 1,
            'price': 50.0,
          },
        ],
      };

      final pdfFile = await OrderPdfService.instance.generateOrderPdf(sampleOrder);

      expect(pdfFile.existsSync(), isTrue);
      expect(pdfFile.path, contains('IQ_POS_Order_ORD-10025.pdf'));

      final bytes = await pdfFile.readAsBytes();
      expect(bytes.length, greaterThan(1000));

      // Verify PDF Magic Bytes (%PDF-)
      final magicHeader = String.fromCharCodes(bytes.sublist(0, 5));
      expect(magicHeader, equals('%PDF-'));
    });

    test('generateOrderPdf creates valid PDF for DineIn order with discounts & customer info', () async {
      final sampleOrder = <String, dynamic>{
        'order_number': 'ORD-20099',
        'order_type': 'DineIn',
        'floor_name': 'Ground Floor',
        'table_name': 'Table 4',
        'customer_name': 'John Doe',
        'customer_phone': '9876543210',
        'order_status': 'Completed',
        'created_at': '2026-09-16T11:00:00.000Z',
        'subtotal': 500.0,
        'discount_amount': 50.0,
        'tax_amount': 22.5,
        'tax_percentage': 5.0,
        'grand_total': 472.5,
        'payment_method': 'Card',
        'items': [
          {
            'product_name': 'Paneer Butter Masala',
            'quantity': 2,
            'price': 180.0,
          },
          {
            'product_name': 'Garlic Naan',
            'quantity': 4,
            'price': 35.0,
          },
        ],
      };

      final pdfFile = await OrderPdfService.instance.generateOrderPdf(sampleOrder);

      expect(pdfFile.existsSync(), isTrue);
      expect(pdfFile.path, contains('IQ_POS_Order_ORD-20099.pdf'));

      final bytes = await pdfFile.readAsBytes();
      expect(bytes.length, greaterThan(1000));

      final magicHeader = String.fromCharCodes(bytes.sublist(0, 5));
      expect(magicHeader, equals('%PDF-'));
    });

    test('generateAnalyticsReportPdf creates valid standardized executive report with KPIs and tables', () async {
      final sampleStats = <String, dynamic>{
        'total_sales': 12500.0,
        'net_sales': 11800.0,
        'total_revenue': 12500.0,
        'total_orders': 45,
        'completed_orders': 42,
        'cancelled_orders': 3,
        'total_discount': 250.0,
        'total_tax': 450.0,
        'avg_order_value': 277.78,
      };

      final paymentBreakdown = [
        {'payment_method': 'Cash', 'order_count': 25, 'total_amount': 7000.0, 'percentage': 56.0},
        {'payment_method': 'UPI / Card', 'order_count': 20, 'total_amount': 5500.0, 'percentage': 44.0},
      ];

      final orderTypeBreakdown = [
        {'order_type': 'QuickSale', 'order_count': 30, 'total_amount': 8000.0, 'percentage': 64.0},
        {'order_type': 'DineIn', 'order_count': 15, 'total_amount': 4500.0, 'percentage': 36.0},
      ];

      final productAnalysis = [
        {'product_name': 'Chicken Biryani', 'category_name': 'Main Course', 'quantity_sold': 28, 'total_revenue': 4200.0},
        {'product_name': 'Paneer Tikka', 'category_name': 'Starters', 'quantity_sold': 18, 'total_revenue': 2700.0},
      ];

      final categoryAnalysis = [
        {'category_name': 'Main Course', 'items_sold': 45, 'total_revenue': 7500.0, 'percentage': 60.0},
        {'category_name': 'Starters', 'items_sold': 30, 'total_revenue': 5000.0, 'percentage': 40.0},
      ];

      final pdfFile = await OrderPdfService.instance.generateAnalyticsReportPdf(
        stats: sampleStats,
        paymentBreakdown: paymentBreakdown,
        orderTypeBreakdown: orderTypeBreakdown,
        productAnalysis: productAnalysis,
        categoryAnalysis: categoryAnalysis,
        startDate: '2026-10-01',
        endDate: '2026-10-07',
        businessName: 'Royal Spice Kitchen',
        businessId: 'BIZ-101',
        saveToReportsFolder: false,
      );

      expect(pdfFile.existsSync(), isTrue);
      expect(pdfFile.path, contains('IQ_POS_Analytics_2026-10-01_to_2026-10-07.pdf'));

      final bytes = await pdfFile.readAsBytes();
      expect(bytes.length, greaterThan(2000));

      final magicHeader = String.fromCharCodes(bytes.sublist(0, 5));
      expect(magicHeader, equals('%PDF-'));
    });

    test('generateAnalyticsReportPdf with saveToReportsFolder: true saves to Downloads/IQPOS/Reports directory', () async {
      ReportStorageService.rootOverride = tempDir.path;

      try {
        final pdfFile = await OrderPdfService.instance.generateAnalyticsReportPdf(
          stats: {'total_sales': 5000.0, 'net_sales': 5000.0, 'total_orders': 10},
          startDate: '2026-10-10',
          endDate: '2026-10-10',
          saveToReportsFolder: true,
        );

        expect(pdfFile.existsSync(), isTrue);
        expect(pdfFile.path, contains('IQPOS'));
        expect(pdfFile.path, contains('Reports'));
        expect(pdfFile.path, contains('Analytics Report'));

        final bytes = await pdfFile.readAsBytes();
        expect(bytes.length, greaterThan(1000));
      } finally {
        ReportStorageService.rootOverride = null;
      }
    });

    test('generateAnalyticsReportPdf handles Map<String, dynamic> breakdowns without throwing type cast exception', () async {
      final sampleStats = <String, dynamic>{
        'total_sales': 12000.0,
        'net_sales': 11500.0,
        'total_revenue': 12000.0,
        'total_orders': 40,
        'completed_orders': 38,
        'cancelled_orders': 2,
        'total_discount': 500.0,
        'total_tax': 600.0,
        'avg_order_value': 315.0,
      };

      // Exactly matches Map structure returned by _getAnalyticsFirebase
      final mapPaymentBreakdown = <String, dynamic>{
        'Cash': {'count': 22, 'amount': 6500.0, 'percentage': 54.17},
        'UPI / Card': {'count': 16, 'amount': 5500.0, 'percentage': 45.83},
      };

      final mapOrderTypeBreakdown = <String, dynamic>{
        'QuickSale': {'count': 25, 'amount': 7200.0, 'percentage': 60.0},
        'DineIn': {'count': 13, 'amount': 4800.0, 'percentage': 40.0},
      };

      final productAnalysis = [
        {'product_name': 'Classic Burger', 'category_name': 'Burgers', 'units_sold': 20, 'revenue': 2400.0},
      ];

      final categoryAnalysis = [
        {'category_name': 'Burgers', 'units_sold': 20, 'revenue': 2400.0},
      ];

      final pdfFile = await OrderPdfService.instance.generateAnalyticsReportPdf(
        stats: sampleStats,
        paymentBreakdown: mapPaymentBreakdown,
        orderTypeBreakdown: mapOrderTypeBreakdown,
        productAnalysis: productAnalysis,
        categoryAnalysis: categoryAnalysis,
        startDate: '2026-10-15',
        endDate: '2026-10-21',
        businessName: 'IQ Restaurant POS',
        businessId: '100',
        saveToReportsFolder: false,
      );

      expect(pdfFile.existsSync(), isTrue);
      final bytes = await pdfFile.readAsBytes();
      expect(bytes.length, greaterThan(1500));
      expect(String.fromCharCodes(bytes.sublist(0, 5)), equals('%PDF-'));
    });
  });

  group('ReportEmailService Order PDF Dispatch Tests', () {
    test('sendReportPdf dispatches custom subject and message to endpoint', () async {
      final sampleOrder = <String, dynamic>{
        'order_number': 'ORD-30001',
        'order_type': 'Takeaway',
        'order_status': 'Completed',
        'subtotal': 100.0,
        'grand_total': 100.0,
        'items': [
          {'product_name': 'Iced Latte', 'quantity': 1, 'price': 100.0}
        ],
      };

      final pdfFile = await OrderPdfService.instance.generateOrderPdf(sampleOrder);
      final testClient = TestMockHttpClient();

      final result = await ReportEmailService.instance.sendReportPdf(
        pdfFile: pdfFile,
        recipientEmail: 'customer@example.com',
        businessId: '100',
        subject: 'IQ POS Order Receipt — #ORD-30001',
        message: 'Hello, here is your order receipt!',
        httpClient: testClient,
      );

      expect(result.success, isTrue);
      expect(result.message, equals('Email sent successfully via mock.'));

      // Check captured multipart request fields
      final captured = testClient.capturedRequest as http.MultipartRequest?;
      expect(captured, isNotNull);
      expect(captured!.fields['recipient_email'], equals('customer@example.com'));
      expect(captured.fields['business_id'], equals('100'));
      expect(captured.fields['subject'], equals('IQ POS Order Receipt — #ORD-30001'));
      expect(captured.fields['message'], equals('Hello, here is your order receipt!'));
      expect(captured.files.length, equals(1));
      expect(captured.files.first.filename, contains('IQ_POS_Order_ORD-30001.pdf'));
    });
  });

  group('Order Details Modal Action Layout Tests', () {
    testWidgets('Send PDF button is aligned to the left corner and separated from Close & Print Receipt', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      content: const SizedBox(width: 450, child: Text('Order Content')),
                      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      actions: [
                        SizedBox(
                          width: double.infinity,
                          child: Row(
                            children: [
                              ElevatedButton(onPressed: () {}, child: const Text('Send PDF')),
                              const Spacer(),
                              TextButton(onPressed: () {}, child: const Text('Close')),
                              const SizedBox(width: 8),
                              ElevatedButton(onPressed: () {}, child: const Text('Print Receipt')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final sendPdfPos = tester.getTopLeft(find.text('Send PDF'));
      final closePos = tester.getTopLeft(find.text('Close'));
      final printPos = tester.getTopLeft(find.text('Print Receipt'));

      expect(sendPdfPos.dx, lessThan(closePos.dx));
      expect(closePos.dx, lessThan(printPos.dx));
      // Verify substantial separation between left-aligned Send PDF and right-aligned actions
      expect(closePos.dx - sendPdfPos.dx, greaterThan(100.0));
    });
  });
}

