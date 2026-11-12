import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/receipt_model.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/printing/esc_pos.dart';
import 'package:flutter_frontend/screens/sales_history_screen.dart';
import 'package:flutter_frontend/services/cash_float_service.dart';
import 'package:flutter_frontend/services/order_pdf_service.dart';
import 'package:flutter_frontend/services/order_service.dart';
import 'package:flutter_frontend/services/printer_service.dart';
import 'package:flutter_frontend/services/settings_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/widgets/receipt_preview_dialog.dart';

const _testUser = UserModel(
  id: 7,
  businessId: '100',
  companyName: 'Spice Garden',
  username: 'cashier1',
  email: 'cashier@test.com',
  phone: '9999999999',
  industry: 'Restaurant',
  role: 'Cashier',
);

const _testTerminal = TerminalModel(
  id: 1,
  businessId: '100',
  terminalName: 'Main POS',
  terminalCode: 'POS-01',
  terminalType: 'Primary',
  status: 'Active',
  printReceipt: false,
);

void _assertNoException(WidgetTester tester, String stage) {
  final err = tester.takeException();
  if (err != null) {
    fail('Unexpected exception at [$stage]: $err');
  }
}

Map<String, dynamic> _beforeGstOrderMap() => <String, dynamic>{
      'id': 501,
      'order_number': 'ORD-700101',
      'order_type': 'QuickSale',
      'order_status': 'Completed',
      'refund_status': 'No Refund',
      'total_refunded_amount': 0.0,
      'payment_method': 'Cash',
      'created_at': '2026-11-12T10:15:00.000Z',
      'subtotal': 1000.0,
      'discount_amount': 0.0,
      'coupon_discount_amount': 100.0,
      'coupon_deduction_mode': 'before_gst',
      'applied_coupon_code': 'DIWALI100',
      'tax_percentage': 5.0,
      'tax_amount': 45.0,
      'grand_total': 945.0,
      'coupon_details': {
        'id': 11,
        'sale_id': 501,
        'coupon_id': null, // Original coupon deleted in Admin — snapshot must survive
        'coupon_name': 'Diwali Offer',
        'coupon_code': 'DIWALI100',
        'coupon_type': 'Discount',
        'discount_type': 'fixed',
        'coupon_value': 100.0,
        'actual_discount_amount': 100.0,
        'deduction_mode': 'before_gst',
        'applied_at': '2026-11-12T10:15:02.000Z',
        'is_staged': false,
      },
      'items': [
        {
          'id': 1,
          'product_name': 'Paneer Tikka Platter',
          'quantity': 2,
          'refunded_quantity': 0,
          'price': 500.0,
        },
      ],
    };

Map<String, dynamic> _afterGstVoucherOrderMap() => <String, dynamic>{
      'id': 502,
      'order_number': 'ORD-700102',
      'order_type': 'DineIn',
      'floor_name': 'Ground Floor',
      'table_name': 'Table 4',
      'order_status': 'Completed',
      'refund_status': 'No Refund',
      'total_refunded_amount': 0.0,
      'payment_method': 'Card',
      'created_at': '2026-11-12T11:20:00.000Z',
      'subtotal': 1000.0,
      'discount_amount': 0.0,
      'coupon_discount_amount': 100.0,
      'coupon_deduction_mode': 'after_gst',
      'applied_coupon_code': 'VOUCH100',
      'tax_percentage': 5.0,
      'tax_amount': 50.0,
      'grand_total': 950.0,
      'coupon_details': {
        'id': 12,
        'sale_id': 502,
        'coupon_id': 88,
        'coupon_name': 'Festive Gift Voucher',
        'coupon_code': 'VOUCH100',
        'coupon_type': 'Voucher',
        'discount_type': 'fixed',
        'coupon_value': 100.0,
        'actual_discount_amount': 100.0,
        'deduction_mode': 'after_gst',
        'applied_at': '2026-11-12T11:20:05.000Z',
        'is_staged': false,
      },
      'items': [
        {
          'id': 2,
          'product_name': 'Special Thali',
          'quantity': 4,
          'refunded_quantity': 0,
          'price': 250.0,
        },
      ],
    };

Map<String, dynamic> _afterGstPromoCombinedOrderMap() => <String, dynamic>{
      'id': 503,
      'order_number': 'ORD-700103',
      'order_type': 'QuickSale',
      'order_status': 'Pending',
      'refund_status': 'No Refund',
      'total_refunded_amount': 0.0,
      'payment_method': 'Cash',
      'created_at': '2026-11-12T12:00:00.000Z',
      'subtotal': 30.0,
      'discount_amount': 10.0,
      'coupon_discount_amount': 15.0,
      'coupon_deduction_mode': 'after_gst',
      'applied_coupon_code': 'PROMO15',
      'tax_percentage': 10.0,
      'tax_amount': 2.0,
      'grand_total': 7.0,
      'coupon_details': {
        'sale_id': 503,
        'coupon_id': 99,
        'coupon_name': 'Lunch Promo',
        'coupon_code': 'PROMO15',
        'coupon_type': 'Promo Code',
        'discount_type': 'fixed',
        'coupon_value': 15.0,
        'actual_discount_amount': 15.0,
        'deduction_mode': 'after_gst',
        'applied_at': null,
        'is_staged': true,
      },
      'items': [
        {
          'id': 3,
          'product_name': 'Masala Chai',
          'quantity': 1,
          'refunded_quantity': 0,
          'price': 30.0,
        },
      ],
    };

Map<String, dynamic> _plainOrderMap() => <String, dynamic>{
      'id': 504,
      'order_number': 'ORD-700104',
      'order_type': 'QuickSale',
      'order_status': 'Completed',
      'refund_status': 'No Refund',
      'total_refunded_amount': 0.0,
      'payment_method': 'Cash',
      'created_at': '2026-11-12T09:00:00.000Z',
      'subtotal': 100.0,
      'discount_amount': 0.0,
      'tax_percentage': 5.0,
      'tax_amount': 5.0,
      'grand_total': 105.0,
      'items': [
        {
          'id': 4,
          'product_name': 'Cold Coffee',
          'quantity': 1,
          'refunded_quantity': 0,
          'price': 100.0,
        },
      ],
    };

Future<void> _setupSalesHistoryEnv(MockClient client) async {
  SharedPreferences.setMockInitialValues({
    AppConstants.prefToken: 'test-token',
    AppConstants.prefUser: jsonEncode(_testUser.toJson()),
    AppConstants.prefTerminal: jsonEncode(_testTerminal.toJson()),
  });
  PrinterService.instance.resetMigrationCache();
  SettingsService.setMockSqliteDb(null);
  await TerminalService.instance.loadStoredTerminal();
  CashFloatService.instance.isOpen.value = true;
  CashFloatService.instance.client = client;
  TerminalService.instance.client = client;
  OrderService.instance.client = client;
  SettingsService.instance.client = client;
}

MockClient _buildSalesHistoryClient() {
  final allOrders = [
    _beforeGstOrderMap(),
    _afterGstVoucherOrderMap(),
    _afterGstPromoCombinedOrderMap(),
    _plainOrderMap(),
  ];

  return MockClient((request) async {
    final path = request.url.path;

    if (path.endsWith('/api/orders/stats')) {
      return http.Response(
        jsonEncode({
          'success': true,
          'stats': {
            'all': allOrders.length,
            'completed': 3,
            'pending': 1,
            'cancelled': 0,
          },
        }),
        200,
      );
    }

    if (path.endsWith('/api/orders')) {
      return http.Response(
        jsonEncode({
          'success': true,
          'orders': allOrders,
          'pagination': {'total': allOrders.length, 'page': 1, 'totalPages': 1},
        }),
        200,
      );
    }

    final orderMatch = RegExp(r'/api/orders/(\d+)$').firstMatch(path);
    if (orderMatch != null) {
      final id = int.parse(orderMatch.group(1)!);
      final found = allOrders.firstWhere(
        (o) => o['id'] == id,
        orElse: () => allOrders.first,
      );
      return http.Response(
        jsonEncode({'success': true, 'order': found}),
        200,
      );
    }

    return http.Response(jsonEncode({'success': true}), 200);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReceiptOrder coupon snapshot mapping', () {
    test('extracts immutable sales_coupon_details snapshot even if coupon_id is null', () {
      final ro = ReceiptOrder.fromOrderMap(_beforeGstOrderMap());
      expect(ro.hasCoupon, isTrue);
      expect(ro.isBeforeGstCoupon, isTrue);
      expect(ro.isAfterGstCoupon, isFalse);
      expect(ro.couponName, equals('Diwali Offer'));
      expect(ro.couponCode, equals('DIWALI100'));
      expect(ro.couponType, equals('Discount'));
      expect(ro.couponDiscount, equals(100.0));
      expect(ro.couponAppliedAt, equals('2026-11-12T10:15:02.000Z'));
      expect(ro.total, equals(945.0));
    });

    test('infers after_gst for Voucher and Promo Code snapshots', () {
      final voucher = ReceiptOrder.fromOrderMap(_afterGstVoucherOrderMap());
      expect(voucher.hasCoupon, isTrue);
      expect(voucher.isAfterGstCoupon, isTrue);
      expect(voucher.couponType, equals('Voucher'));
      expect(voucher.total, equals(950.0));

      final promo = ReceiptOrder.fromOrderMap({
        'order_number': 'ORD-FALLBACK',
        'subtotal': 1000.0,
        'discount_amount': 0.0,
        'coupon_discount_amount': 100.0,
        'applied_coupon_code': 'PROMO100',
        'coupon_name': 'Promo Deal',
        'coupon_type': 'Promo Code',
        'tax_percentage': 5.0,
        'tax_amount': 50.0,
        'grand_total': 950.0,
      });
      expect(promo.hasCoupon, isTrue);
      expect(promo.isAfterGstCoupon, isTrue);
      expect(promo.couponName, equals('Promo Deal'));
      expect(promo.couponCode, equals('PROMO100'));
    });
  });

  group('ESC/POS Thermal Buffer Coupon Layout', () {
    test('Before-GST Discount coupon prints Coupon before Taxable Subtotal and Tax on 80mm & 58mm', () async {
      final map = _beforeGstOrderMap();
      final order = ReceiptOrder.fromOrderMap(map);
      final items = ReceiptData.itemsFromOrderMap(map);

      for (final paper in [PaperSize.mm80, PaperSize.mm58]) {
        final bytes = await buildReceiptBuffer(ReceiptData(
          businessName: 'Spice Garden',
          paperSize: paper,
          order: order,
          items: items,
        ));
        final text = utf8.decode(bytes, allowMalformed: true);

        final idxSub = text.indexOf('Subtotal');
        final idxCoupon = text.indexOf('Coupon (Discount)');
        final idxName = text.indexOf('Diwali Offer');
        final idxCode = text.indexOf('Code: DIWALI100 [Discount]');
        final idxTaxable = text.indexOf('Taxable Subtotal');
        final idxTax = text.indexOf('Tax (5%)');
        final idxTotal = text.lastIndexOf('Total');

        expect(idxSub, greaterThan(0));
        expect(idxCoupon, greaterThan(idxSub));
        expect(idxName, greaterThan(idxCoupon));
        expect(idxCode, greaterThan(idxName));
        expect(idxTaxable, greaterThan(idxCode));
        expect(idxTax, greaterThan(idxTaxable));
        expect(idxTotal, greaterThan(idxTax));
        expect(text, contains('- Rs 100.00'));
        expect(text, contains('Rs 900.00'));
        expect(text, contains('+ Rs 45.00'));
        expect(text, contains('Rs 945.00'));
      }
    });

    test('After-GST Voucher & Promo Code print Tax -> Total Incl. GST -> Coupon -> Total', () async {
      final map = _afterGstPromoCombinedOrderMap();
      final order = ReceiptOrder.fromOrderMap(map);
      final items = ReceiptData.itemsFromOrderMap(map);

      final bytes = await buildReceiptBuffer(ReceiptData(
        businessName: 'Spice Garden',
        paperSize: PaperSize.mm80,
        order: order,
        items: items,
      ));
      final text = utf8.decode(bytes, allowMalformed: true);

      final idxSub = text.indexOf('Subtotal');
      final idxDisc = text.indexOf('Discount');
      final idxTaxable = text.indexOf('Taxable Subtotal');
      final idxTax = text.indexOf('Tax (10%)');
      final idxIncl = text.indexOf('Total Incl. GST');
      final idxCoupon = text.indexOf('Coupon (Promo Code)');
      final idxName = text.indexOf('Lunch Promo');
      final idxCode = text.indexOf('Code: PROMO15 [Promo Code]');
      final idxTotal = text.lastIndexOf('Total');

      expect(idxSub, greaterThan(0));
      expect(idxDisc, greaterThan(idxSub));
      expect(idxTaxable, greaterThan(idxDisc));
      expect(idxTax, greaterThan(idxTaxable));
      expect(idxIncl, greaterThan(idxTax));
      expect(idxCoupon, greaterThan(idxIncl));
      expect(idxName, greaterThan(idxCoupon));
      expect(idxCode, greaterThan(idxName));
      expect(idxTotal, greaterThan(idxCode));
      expect(text, contains('- Rs 15.00'));
      expect(text, contains('Rs 22.00'));
      expect(text, contains('Rs 7.00'));
    });
  });

  group('ReceiptPreviewDialog Coupon Breakdown', () {
    testWidgets('displays Before-GST and After-GST coupon breakdown clearly', (tester) async {
      SharedPreferences.setMockInitialValues({});
      PrinterService.instance.resetMigrationCache();
      SettingsService.setMockSqliteDb(null);

      final beforeOrder = ReceiptOrder.fromOrderMap(_beforeGstOrderMap());
      final beforeItems = ReceiptData.itemsFromOrderMap(_beforeGstOrderMap());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptPreviewDialog(
              order: beforeOrder,
              items: beforeItems,
              businessName: 'Spice Garden',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _assertNoException(tester, 'Before-GST ReceiptPreviewDialog');

      expect(find.text('Coupon (Discount)'), findsOneWidget);
      expect(find.textContaining('Diwali Offer · DIWALI100 · [Discount]'), findsOneWidget);
      expect(find.text('Taxable Subtotal'), findsOneWidget);
      expect(find.text('− ₹100.00'), findsOneWidget);
      expect(find.text('₹945.00'), findsOneWidget);

      final afterOrder = ReceiptOrder.fromOrderMap(_afterGstVoucherOrderMap());
      final afterItems = ReceiptData.itemsFromOrderMap(_afterGstVoucherOrderMap());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptPreviewDialog(
              order: afterOrder,
              items: afterItems,
              businessName: 'Spice Garden',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      _assertNoException(tester, 'After-GST ReceiptPreviewDialog');

      expect(find.text('Total Incl. GST'), findsOneWidget);
      expect(find.text('Coupon (Voucher)'), findsOneWidget);
      expect(find.textContaining('Festive Gift Voucher · VOUCH100 · [Voucher]'), findsOneWidget);
      expect(find.text('₹1050.00'), findsOneWidget);
      expect(find.text('₹950.00'), findsOneWidget);
    });
  });

  group('OrderPdfService Coupon Invoice Generation', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('coupon_pdf_test_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('generates valid PDFs for Before-GST Discount and After-GST Promo/Voucher orders', () async {
      final f1 = await OrderPdfService.instance.generateOrderPdf(_beforeGstOrderMap());
      expect(f1.existsSync(), isTrue);
      final b1 = await f1.readAsBytes();
      expect(b1.length, greaterThan(1000));
      expect(String.fromCharCodes(b1.sublist(0, 5)), equals('%PDF-'));

      final f2 = await OrderPdfService.instance.generateOrderPdf(_afterGstPromoCombinedOrderMap());
      expect(f2.existsSync(), isTrue);
      final b2 = await f2.readAsBytes();
      expect(b2.length, greaterThan(1000));
      expect(String.fromCharCodes(b2.sublist(0, 5)), equals('%PDF-'));
    });
  });

  group('SalesHistoryScreen Coupon Column & Modals', () {
    for (final size in const [Size(1280, 800), Size(960, 700)]) {
      testWidgets(
        'renders COUPON / DISCOUNT column and Before/After-GST Order Details modals cleanly at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final client = _buildSalesHistoryClient();
          await _setupSalesHistoryEnv(client);

          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(body: SalesHistoryScreen()),
            ),
          );
          await tester.pumpAndSettle();
          _assertNoException(tester, 'render SalesHistoryScreen at $size');

          // Table header & coupon cell values
          expect(find.text('COUPON / DISCOUNT'), findsOneWidget);
          expect(find.text('Diwali Offer'), findsOneWidget);
          expect(find.text('DIWALI100'), findsOneWidget);
          expect(find.text('Discount'), findsOneWidget);
          expect(find.text('-₹100.00'), findsWidgets);

          expect(find.text('Festive Gift Voucher'), findsOneWidget);
          expect(find.text('VOUCH100'), findsOneWidget);
          expect(find.text('Voucher'), findsOneWidget);

          expect(find.text('Lunch Promo'), findsOneWidget);
          expect(find.text('PROMO15'), findsOneWidget);
          expect(find.text('Promo Code'), findsOneWidget);
          expect(find.text('Manual: -₹10.00'), findsOneWidget);

          // Open Before-GST Order Details modal (#ORD-700101)
          await tester.tap(find.text('#ORD-700101'));
          await tester.pumpAndSettle();
          _assertNoException(tester, 'open Before-GST Order Details at $size');

          expect(find.text('Order Details — #ORD-700101'), findsOneWidget);
          expect(find.text('Before GST'), findsOneWidget);
          expect(find.text('Taxable Subtotal'), findsOneWidget);
          expect(find.text('Coupon (Discount · DIWALI100)'), findsOneWidget);
          expect(find.text('₹945.00'), findsWidgets);

          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();

          // Open After-GST Voucher Order Details modal (#ORD-700102)
          await tester.tap(find.text('#ORD-700102'));
          await tester.pumpAndSettle();
          _assertNoException(tester, 'open After-GST Voucher Order Details at $size');

          expect(find.text('Order Details — #ORD-700102'), findsOneWidget);
          expect(find.text('After GST'), findsOneWidget);
          expect(find.text('Total Including GST'), findsOneWidget);
          expect(find.text('Coupon (Voucher · VOUCH100)'), findsOneWidget);
          expect(find.text('₹950.00'), findsWidgets);

          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();

          // Open Pending combined Promo Code Order modal (#ORD-700103)
          await tester.tap(find.text('#ORD-700103'));
          await tester.pumpAndSettle();
          _assertNoException(tester, 'open Pending Order modal at $size');

          expect(find.text('Pending Order — #ORD-700103'), findsOneWidget);
          expect(find.text('Normal Discount'), findsOneWidget);
          expect(find.text('Total Including GST'), findsOneWidget);
          expect(find.text('Coupon (Promo Code · PROMO15)'), findsOneWidget);
        },
      );
    }
  });
}
