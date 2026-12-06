import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/constants/pos_sections.dart';
import 'package:flutter_frontend/screens/sales_commission_screen.dart';
import 'package:flutter_frontend/screens/staff_commission_details_screen.dart';
import 'package:flutter_frontend/services/sales_commission_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/utils/sales_commission_helpers.dart';
import 'package:flutter_frontend/widgets/app_header.dart';
import 'package:flutter_frontend/widgets/sales_commission_chart.dart';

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

  group('Sales Commission Helpers', () {
    test('dateRangeForCommissionFilter computes exact preset bounds', () {
      final anchor = DateTime(2026, 12, 6, 15, 30);

      final todayRange = dateRangeForCommissionFilter(
        CommissionDateFilter.today,
        now: anchor,
      );
      expect(todayRange.startDate, DateTime(2026, 12, 6, 0, 0, 0));
      expect(todayRange.endDate, DateTime(2026, 12, 6, 23, 59, 59));

      final last7 = dateRangeForCommissionFilter(
        CommissionDateFilter.last7Days,
        now: anchor,
      );
      expect(last7.startDate, DateTime(2026, 11, 30, 0, 0, 0));
      expect(last7.endDate, DateTime(2026, 12, 6, 23, 59, 59));

      final thisMonth = dateRangeForCommissionFilter(
        CommissionDateFilter.thisMonth,
        now: anchor,
      );
      expect(thisMonth.startDate, DateTime(2026, 12, 1, 0, 0, 0));

      final allTime = dateRangeForCommissionFilter(
        CommissionDateFilter.allTime,
        now: anchor,
      );
      expect(allTime.startDate, isNull);
      expect(allTime.endDate, isNull);
    });

    test(
      'groupCommissionEntriesByOrder aggregates multiple rules for the same order',
      () {
        final entries = [
          CommissionLedgerEntry(
            id: 1,
            orderId: 101,
            orderNumber: '10045',
            orderType: 'DineIn',
            orderGrandTotal: 450.0,
            productName: 'Paneer Tikka',
            categoryName: 'Starters',
            groupName: 'VIP',
            ruleSource: 'product_group',
            commissionType: 'Percentage',
            configuredValue: 1.0,
            eligibleAmount: 250.0,
            commissionAmount: 2.5,
            createdAt: '2026-12-06T10:15:00Z',
          ),
          CommissionLedgerEntry(
            id: 2,
            orderId: 101,
            orderNumber: '10045',
            orderType: 'DineIn',
            orderGrandTotal: 450.0,
            productName: 'Biryani',
            categoryName: 'Mains',
            groupName: 'VIP',
            ruleSource: 'product_group',
            commissionType: 'Fixed',
            configuredValue: 5.0,
            eligibleAmount: 200.0,
            commissionAmount: 5.0,
            createdAt: '2026-12-06T10:15:00Z',
          ),
          CommissionLedgerEntry(
            id: 3,
            orderId: 102,
            orderNumber: '#10048',
            orderType: 'QuickSale',
            orderGrandTotal: 300.0,
            productName: null,
            categoryName: null,
            groupName: null,
            ruleSource: 'staff_percentage',
            commissionType: 'Percentage',
            configuredValue: 2.0,
            eligibleAmount: 300.0,
            commissionAmount: 8.0,
            createdAt: '2026-12-06T11:20:00Z',
          ),
        ];

        final grouped = groupCommissionEntriesByOrder(entries);
        expect(grouped, hasLength(2));

        expect(grouped[0].displayOrderNumber, '#10045');
        expect(grouped[0].orderTypeLabel, 'Dine-In');
        expect(grouped[0].productValue, 450.0);
        expect(grouped[0].commissionAmount, 7.5);
        expect(grouped[0].entries, hasLength(2));

        expect(grouped[1].displayOrderNumber, '#10048');
        expect(grouped[1].orderTypeLabel, 'Quick Sale');
        expect(grouped[1].productValue, 300.0);
        expect(grouped[1].commissionAmount, 8.0);
      },
    );

    test(
      'computeOrderTypeBreakdown & buildLast7DaysCommissionPoints aggregate accurately',
      () {
        final anchorDay = DateTime(2026, 12, 6);
        final entries = [
          CommissionLedgerEntry(
            id: 1,
            orderId: 201,
            orderNumber: '201',
            orderType: 'DineIn',
            orderGrandTotal: 1000.0,
            productName: 'Item A',
            categoryName: null,
            groupName: null,
            ruleSource: 'product_group',
            commissionType: 'Percentage',
            configuredValue: 1.0,
            eligibleAmount: 500.0,
            commissionAmount: 5.0,
            createdAt: '2026-12-06T09:00:00',
          ),
          CommissionLedgerEntry(
            id: 2,
            orderId: 201,
            orderNumber: '201',
            orderType: 'DineIn',
            orderGrandTotal: 1000.0,
            productName: 'Item B',
            categoryName: null,
            groupName: null,
            ruleSource: 'product_group',
            commissionType: 'Fixed',
            configuredValue: 2.5,
            eligibleAmount: 500.0,
            commissionAmount: 2.5,
            createdAt: '2026-12-06T09:00:00',
          ),
          CommissionLedgerEntry(
            id: 3,
            orderId: 202,
            orderNumber: '202',
            orderType: 'QuickSale',
            orderGrandTotal: 500.0,
            productName: null,
            categoryName: null,
            groupName: null,
            ruleSource: 'staff_percentage',
            commissionType: 'Percentage',
            configuredValue: 1.6,
            eligibleAmount: 500.0,
            commissionAmount: 8.0,
            createdAt: '2026-11-30T14:00:00',
          ),
          CommissionLedgerEntry(
            id: 4,
            orderId: 203,
            orderNumber: '203',
            orderType: 'Takeaway',
            orderGrandTotal: 250.0,
            productName: null,
            categoryName: null,
            groupName: null,
            ruleSource: 'staff_fixed',
            commissionType: 'Fixed',
            configuredValue: 4.0,
            eligibleAmount: 250.0,
            commissionAmount: 4.0,
            createdAt: '2026-12-06T12:00:00',
          ),
        ];

        final breakdown = computeOrderTypeBreakdown(entries);
        expect(breakdown.dineInAmount, 7.5);
        expect(breakdown.quickSaleAmount, 8.0);
        expect(breakdown.otherTypes, hasLength(1));
        expect(breakdown.otherTypes.first.label, 'Takeaway');
        expect(breakdown.otherTypes.first.amount, 4.0);
        expect(breakdown.totalAmount, 19.5);

        final points = buildLast7DaysCommissionPoints(
          entries,
          endDate: anchorDay,
        );
        expect(points, hasLength(7));
        expect(points.first.label, '30 Nov');
        expect(points.first.amount, 8.0);
        // 8.0 / 500.0 * 100 = 1.6%
        expect(points.first.percentage, closeTo(1.6, 0.001));

        expect(points.last.label, '06 Dec');
        // 5.0 + 2.5 + 4.0 = 11.5; distinct order sales = 1000 + 250 = 1250 -> 0.92%
        expect(points.last.amount, closeTo(11.5, 0.001));
        expect(points.last.percentage, closeTo(0.92, 0.001));
      },
    );
  });

  group('Sales Commission Header & Screen', () {
    testWidgets(
      'Settings dropdown includes Sales Commission and navigates when selected',
      (tester) async {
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
      },
    );

    testWidgets(
      'SalesCommissionScreen renders Group UI, filters staff, and navigates to StaffCommissionDetailsScreen',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var summaryCalls = 0;
        var detailsCalls = 0;

        SalesCommissionService.instance.client = MockClient((req) async {
          expect(req.url.queryParameters['business_id'], '988');
          if (req.url.path.endsWith('/api/sales-commission/staff-summary')) {
            summaryCalls++;
            return http.Response(
              jsonEncode({
                'success': true,
                'business_id': '988',
                'total_commission_amount': 185.0,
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
                  {
                    'user_id': 8,
                    'username': 'cashier_anu',
                    'role': 'Cashier',
                    'status': 'Active',
                    'sales_commission_percentage': 2.5,
                    'order_count': 2,
                    'product_based_commission_earned': 10.0,
                    'fixed_amount_commission_earned': 0.0,
                    'percentage_based_commission_earned': 25.0,
                    'total_commission_amount': 35.0,
                  },
                ],
              }),
              200,
            );
          }

          if (req.url.path.endsWith('/api/sales-commission/staff/7/details')) {
            detailsCalls++;
            final todayStr = DateTime.now().toIso8601String();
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
                    'created_at': todayStr,
                  },
                  {
                    'id': 2,
                    'order_id': 91,
                    'order_number': 'ORD-0091',
                    'order_type': 'DineIn',
                    'order_grand_total': 1200.0,
                    'product_name': 'Chef Salad',
                    'group_name': 'VIP Combos',
                    'rule_source': 'staff_fixed',
                    'commission_type': 'Fixed',
                    'configured_value': 50.0,
                    'eligible_amount': 300.0,
                    'commission_amount': 50.0,
                    'created_at': todayStr,
                  },
                  {
                    'id': 3,
                    'order_id': 92,
                    'order_number': '10048',
                    'order_type': 'QuickSale',
                    'order_grand_total': 800.0,
                    'product_name': null,
                    'group_name': null,
                    'rule_source': 'staff_percentage',
                    'commission_type': 'Percentage',
                    'configured_value': 5.0,
                    'eligible_amount': 800.0,
                    'commission_amount': 40.0,
                    'created_at': todayStr,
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

        expect(summaryCalls, 1);
        expect(find.text('Sales Commission'), findsOneWidget);
        expect(find.text('Total Commission Earned'), findsOneWidget);
        expect(find.text('Staff Members'), findsOneWidget);
        expect(find.text('Commission Orders'), findsOneWidget);
        expect(find.text('₹185.00'), findsOneWidget);
        expect(find.byType(SalesCommissionComboChart), findsOneWidget);

        expect(find.text('waiter_ravi'), findsOneWidget);
        expect(find.text('cashier_anu'), findsOneWidget);
        expect(find.text('View Details'), findsNWidgets(2));

        // Search filter narrows staff list immediately.
        await tester.enterText(
          find.byType(TextField),
          'ravi',
        );
        await tester.pumpAndSettle();
        expect(find.text('waiter_ravi'), findsOneWidget);
        expect(find.text('cashier_anu'), findsNothing);

        // Tap Apply re-fetches summary.
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(summaryCalls, 2);

        // Navigate to StaffCommissionDetailsScreen via View Details.
        await tester.tap(find.text('View Details'));
        await tester.pumpAndSettle();

        expect(find.byType(StaffCommissionDetailsScreen), findsOneWidget);
        // Today triggers primary details + 7-day trend lookup.
        expect(detailsCalls, 2);

        // Verify Staff Header, 4 KPI cards, Orders table, Selected Order Details, Chart & Order Type card.
        expect(find.text('waiter_ravi'), findsOneWidget);
        expect(find.text('Staff'), findsOneWidget);
        expect(find.text('Product-based Commission Earned'), findsOneWidget);
        expect(find.text('₹60.00'), findsWidgets);
        expect(find.text('Fixed Amount Commission Earned'), findsOneWidget);
        expect(find.text('₹50.00'), findsWidgets);
        expect(find.text('Percentage-based Commission Earned'), findsOneWidget);
        expect(find.text('₹40.00'), findsWidgets);
        expect(find.text('Total Commission Earned'), findsOneWidget);
        expect(find.text('Orders for waiter_ravi (Today)'), findsOneWidget);

        // Order #ORD-0091 has two entries combined (60 + 50 = 110.00), initially selected.
        expect(find.text('#ORD-0091'), findsOneWidget);
        expect(find.text('₹110.00'), findsWidgets);
        expect(
          find.text('Order #ORD-0091 – Commission Details'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Special Platter • product_group'),
          findsOneWidget,
        );

        // Select second order (#10048) via its View button.
        final viewButtons = find.text('View');
        expect(viewButtons, findsNWidgets(2));
        await tester.tap(viewButtons.at(1));
        await tester.pumpAndSettle();
        expect(
          find.text('Order #10048 – Commission Details'),
          findsOneWidget,
        );

        // Dismiss the Order Commission Details card with the close button.
        await tester.tap(find.byTooltip('Close order details'));
        await tester.pumpAndSettle();
        expect(
          find.text('Order #10048 – Commission Details'),
          findsNothing,
        );

        // Verify Bottom Grid: Last 7 Days Chart + Order Type split.
        expect(find.text('Commission Overview (Last 7 Days)'), findsOneWidget);
        expect(find.byType(SalesCommissionComboChart), findsOneWidget);
        expect(find.text('Orders by Order Type (Today)'), findsOneWidget);
        expect(find.text('Dine-In'), findsWidgets);
        expect(find.text('Quick Sale'), findsWidgets);

        // Navigate back to Group Screen.
        await tester.tap(find.byTooltip('Back to Sales Commission'));
        await tester.pumpAndSettle();
        expect(find.byType(StaffCommissionDetailsScreen), findsNothing);
        expect(find.byType(SalesCommissionScreen), findsOneWidget);
      },
    );

    testWidgets(
      'Group and Details screens render cleanly on narrow viewport without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(520, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SalesCommissionService.instance.client = MockClient((req) async {
          if (req.url.path.endsWith('/api/sales-commission/staff-summary')) {
            return http.Response(
              jsonEncode({
                'success': true,
                'business_id': '988',
                'total_commission_amount': 15.5,
                'staff': [
                  {
                    'user_id': 3,
                    'username': 'sivan',
                    'role': 'Admin',
                    'status': 'Active',
                    'sales_commission_percentage': 0.75,
                    'order_count': 2,
                    'product_based_commission_earned': 7.5,
                    'fixed_amount_commission_earned': 0.0,
                    'percentage_based_commission_earned': 8.0,
                    'total_commission_amount': 15.5,
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/api/sales-commission/staff/3/details')) {
            return http.Response(
              jsonEncode({
                'success': true,
                'staff': {
                  'user_id': 3,
                  'username': 'sivan',
                  'role': 'Admin',
                  'status': 'Active',
                  'sales_commission_percentage': 0.75,
                },
                'summary': {
                  'order_count': 2,
                  'product_based_commission_earned': 7.5,
                  'fixed_amount_commission_earned': 0.0,
                  'percentage_based_commission_earned': 8.0,
                  'total_commission_earned': 15.5,
                },
                'entries': [
                  {
                    'id': 11,
                    'order_id': 10045,
                    'order_number': '10045',
                    'order_type': 'DineIn',
                    'order_grand_total': 450.0,
                    'product_name': 'Grill Platter',
                    'rule_source': 'product_group',
                    'commission_type': 'Fixed',
                    'configured_value': 7.5,
                    'eligible_amount': 450.0,
                    'commission_amount': 7.5,
                    'created_at': DateTime.now().toIso8601String(),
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

        expect(find.text('sivan'), findsOneWidget);

        await tester.ensureVisible(find.text('View Details'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('View Details'));
        await tester.pumpAndSettle();

        expect(find.byType(StaffCommissionDetailsScreen), findsOneWidget);
        await tester.ensureVisible(find.text('#10045'));
        expect(find.text('#10045'), findsOneWidget);
        expect(find.text('Orders by Order Type (Today)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
