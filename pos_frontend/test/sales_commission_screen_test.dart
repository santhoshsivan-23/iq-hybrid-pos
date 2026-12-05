import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/constants/pos_sections.dart';
import 'package:flutter_frontend/screens/sales_commission_screen.dart';
import 'package:flutter_frontend/services/sales_commission_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/widgets/app_header.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final userJson = jsonEncode({
    'id': 1,
    'business_id': '988',
    'username': 'admin_988',
    'email': 'admin@example.com',
    'role': 'Admin',
    'status': 'Active',
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'test-token',
      AppConstants.prefUser: userJson,
    });
    await TerminalService.instance.clearTerminal();
  });

  tearDown(() {
    SalesCommissionService.instance.client = http.Client();
  });

  group('Sales Commission Header & Screen', () {
    testWidgets('Settings dropdown includes Sales Commission and navigates when selected', (tester) async {
      PosSection? selected;
      tester.view.physicalSize = const Size(1400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppHeader(
              activeSection: PosSection.quickSale,
              onSectionSelected: (sec) => selected = sec,
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      expect(find.text('Sales Commission'), findsOneWidget);
      await tester.tap(find.text('Sales Commission'));
      await tester.pumpAndSettle();

      expect(selected, PosSection.salesCommission);
    });

    testWidgets('SalesCommissionScreen displays staff totals and opens View Details breakdown', (tester) async {
      tester.view.physicalSize = const Size(1400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SalesCommissionService.instance.client = MockClient((req) async {
        expect(req.url.queryParameters['business_id'], '988');
        if (req.url.path.endsWith('/api/sales-commission/staff-summary')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'business_id': '988',
              'total_commission_amount': 150.0,
              'staff': [
                {
                  'user_id': 7,
                  'username': 'waiter_ravi',
                  'role': 'Staff',
                  'status': 'Active',
                  'sales_commission_percentage': 5.0,
                  'order_count': 3,
                  'product_based_commission_earned': 60.0,
                  'fixed_amount_commission_earned': 50.0,
                  'percentage_based_commission_earned': 40.0,
                  'total_commission_amount': 150.0,
                },
              ],
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/api/sales-commission/staff/7/details')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'staff': {
                'user_id': 7,
                'username': 'waiter_ravi',
                'role': 'Staff',
                'status': 'Active',
                'sales_commission_percentage': 5.0,
              },
              'summary': {
                'order_count': 3,
                'product_based_commission_earned': 60.0,
                'fixed_amount_commission_earned': 50.0,
                'percentage_based_commission_earned': 40.0,
                'total_commission_earned': 150.0,
              },
              'entries': [
                {
                  'id': 1,
                  'order_id': 91,
                  'order_number': 'ORD-0091',
                  'order_type': 'DineIn',
                  'order_grand_total': 1200.0,
                  'product_name': 'Special Platter',
                  'group_name': 'VIP Combos',
                  'rule_source': 'product_group',
                  'commission_type': 'Fixed',
                  'configured_value': 60.0,
                  'eligible_amount': 500.0,
                  'commission_amount': 60.0,
                },
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'success': false}), 404);
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SalesCommissionScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('waiter_ravi'), findsOneWidget);
      expect(find.text('Staff'), findsOneWidget);
      expect(find.text('₹150.00'), findsWidgets);
      expect(find.text('View Details'), findsOneWidget);

      await tester.tap(find.text('View Details'));
      await tester.pumpAndSettle();

      expect(find.text('Product-based Commission Earned'), findsOneWidget);
      expect(find.text('₹60.00'), findsWidgets);
      expect(find.text('Fixed Amount Commission Earned'), findsOneWidget);
      expect(find.text('₹50.00'), findsOneWidget);
      expect(find.text('Percentage-based Commission Earned'), findsOneWidget);
      expect(find.text('₹40.00'), findsOneWidget);
      expect(find.text('Total Commission Earned'), findsOneWidget);
      expect(find.text('ORD-0091 (DineIn) • Special Platter'), findsOneWidget);
    });
  });
}
