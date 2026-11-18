import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/services/customer_service.dart';
import 'package:flutter_frontend/widgets/add_customer_dialog.dart';
import 'package:flutter_frontend/widgets/custom_numeric_keypad.dart';
import 'package:flutter_frontend/widgets/customer_details_dialog.dart';
import 'package:flutter_frontend/widgets/customer_order_section.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  ThemeData darkBaseTheme() {
    // Mirrors main.dart dark theme where default inputFill is dark/black
    return ThemeData.dark().copyWith(
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppConstants.inputFill,
      ),
    );
  }

  testWidgets('Add Customer dialog shows "Add Customer" title instead of "Customer Details"', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: darkBaseTheme(),
        home: const Scaffold(
          body: AddCustomerDialog(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Header title is "Add Customer" (also tab label "Add Customer"), never "Customer Details"
    expect(find.text('Add Customer'), findsWidgets);
    expect(find.text('Customer Details'), findsNothing);
    expect(find.text('Search Customer'), findsOneWidget);
  });

  testWidgets('CustomerOrderSection opens Customer Details popup with Add Credit option after customer is added', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    CustomerService.instance.client = MockClient((req) async {
      return http.Response(
        jsonEncode({
          'success': true,
          'customer': {
            'id': 42,
            'name': 'Arun Kumar',
            'phone': '9876543210',
            'credits': 150.0,
            'points': 25,
          },
          'transactions': [],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: darkBaseTheme(),
        home: Scaffold(
          body: CustomerOrderSection(
            customerId: 42,
            customerName: 'Arun Kumar',
            customerPhone: '9876543210',
            customerCredits: 150.0,
            customerPoints: 25,
            onCustomerChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Customer Details in the cart
    await tester.tap(find.text('Customer Details'));
    await tester.pumpAndSettle();

    // Customer Details popup opens with customer info, credits, points, and Add Credit option
    expect(find.byType(CustomerDetailsDialog), findsOneWidget);
    expect(find.text('Arun Kumar'), findsWidgets);
    expect(find.text('9876543210'), findsWidgets);
    expect(find.text('Available Credits'), findsOneWidget);
    expect(find.text('Available Points'), findsOneWidget);
    expect(find.text('25 pts'), findsOneWidget);
    expect(find.text('Add Credit'), findsOneWidget);
  });

  testWidgets('Add Credit popup has light input background, no Reference field, right-side keypad, and readOnly keyboardType.none input', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Map<String, dynamic>? capturedTopupBody;
    CustomerService.instance.client = MockClient((req) async {
      if (req.url.path.contains('/api/customer/credits/topup')) {
        capturedTopupBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'success': true,
            'customer': {
              'id': 42,
              'name': 'Arun Kumar',
              'phone': '9876543210',
              'credits': 400.0,
              'points': 25,
            },
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{"success": true, "payment_methods": []}', 200);
    });

    double? returnedBalance;

    await tester.pumpWidget(
      MaterialApp(
        theme: darkBaseTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                returnedBalance = await showCreditTopupDialog(
                  context,
                  customerId: 42,
                  customerName: 'Arun Kumar',
                  currentCredits: 150.0,
                );
              },
              child: const Text('Open Add Credit'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Add Credit'));
    await tester.pumpAndSettle();

    // 1. Verify Value Given input exists and Reference Given field is removed
    expect(find.text('Value Given (₹)'), findsOneWidget);
    expect(find.textContaining('Reference'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);

    // 2. Verify input field has light background (not dark AppConstants.inputFill) & suppresses Android keyboard
    final valueField = tester.widget<TextField>(find.byKey(const Key('add_credit_value_input')));
    expect(valueField.decoration?.filled, isTrue);
    expect(valueField.decoration?.fillColor, const Color(0xFFF9FAFB));
    expect(valueField.readOnly, isTrue);
    expect(valueField.keyboardType, TextInputType.none);
    expect(valueField.showCursor, isTrue);

    // 3. Verify right-side CustomNumericKeypad is to the right of the Value Given input
    final inputRect = tester.getRect(find.byKey(const Key('add_credit_value_input')));
    final keypadFinder = find.byType(CustomNumericKeypad);
    expect(keypadFinder, findsOneWidget);
    final keypadRect = tester.getRect(keypadFinder);
    expect(keypadRect.left, greaterThan(inputRect.right));

    // 4. Enter "250" using the right-side numeric keypad
    await tester.tap(find.descendant(of: keypadFinder, matching: find.text('2')));
    await tester.pump();
    await tester.tap(find.descendant(of: keypadFinder, matching: find.text('5')));
    await tester.pump();
    await tester.tap(find.descendant(of: keypadFinder, matching: find.text('0')));
    await tester.pump();

    expect(valueField.controller?.text, '250');

    // 5. Submit top-up and verify payload has no payment_reference
    await tester.tap(find.text('Complete Top-Up'));
    await tester.pumpAndSettle();

    expect(capturedTopupBody, isNotNull);
    expect(capturedTopupBody!['customer_id'], 42);
    expect(capturedTopupBody!['amount'], 250.0);
    expect(capturedTopupBody!.containsKey('payment_reference'), isFalse);
    expect(returnedBalance, 400.0);
  });
}
