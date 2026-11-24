import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/constants/pos_sections.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/services/cash_float_service.dart';
import 'package:flutter_frontend/services/product_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/widgets/cash_float/register_closed_dialog.dart';
import 'package:flutter_frontend/widgets/product_sync_required_dialog.dart';
import 'package:flutter_frontend/widgets/sidebar_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const primaryTerminal = TerminalModel(
    id: 1,
    businessId: '100',
    terminalName: 'Primary POS',
    terminalCode: 'POS-1',
    terminalType: 'Primary',
    status: 'Active',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefTerminal: primaryTerminal.toJsonString(),
    });
    await TerminalService.instance.loadStoredTerminal();
    CashFloatService.instance.isOpen.value = false;
    CashFloatService.instance.currentShift.value = null;
  });

  test('ProductService parses Open Cash Register from /api/products/sync-status', () async {
    final mockClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'success': true,
          'terminal_id': 1,
          'business_id': '100',
          'sync_required': false,
          'pending_count': 0,
          'pending_product_ids': [],
          'message': 'Products are up to date.',
          'productSyncStatus': {
            'status': 'success',
            'sync_required': false,
            'pending_count': 0,
            'pending_product_ids': [],
          },
          'cashRegister': {
            'isOpen': true,
            'status': 'Open',
            'shiftId': 101,
            'shiftNumber': 'SHIFT-001',
            'terminalId': 1,
            'terminalName': 'Primary POS',
            'terminalType': 'Primary',
          },
        }),
        200,
      );
    });

    ProductService.instance.client = mockClient;

    final status = await ProductService.instance.checkSyncStatus(terminalId: 1, businessId: '100');

    expect(status.reachable, isTrue);
    expect(status.syncRequired, isFalse);
    expect(status.isRegisterOpen, isTrue);
    expect(status.registerStatus, 'Open');
    expect(status.cashRegisterData?['shiftNumber'], 'SHIFT-001');

    // In-memory register status should be updated
    expect(CashFloatService.instance.isOpen.value, isTrue);
  });

  test('ProductService parses Closed Cash Register from /api/products/sync-status', () async {
    final mockClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'success': true,
          'terminal_id': 1,
          'business_id': '100',
          'sync_required': false,
          'pending_count': 0,
          'pending_product_ids': [],
          'message': 'Products are up to date.',
          'productSyncStatus': {
            'status': 'success',
          },
          'cashRegister': {
            'isOpen': false,
            'status': 'Closed',
            'shiftId': null,
          },
        }),
        200,
      );
    });

    ProductService.instance.client = mockClient;

    final status = await ProductService.instance.checkSyncStatus(terminalId: 1, businessId: '100');

    expect(status.reachable, isTrue);
    expect(status.syncRequired, isFalse);
    expect(status.isRegisterOpen, isFalse);
    expect(status.registerStatus, 'Closed');

    // In-memory register status should be updated to false
    expect(CashFloatService.instance.isOpen.value, isFalse);
  });

  testWidgets('checkProductSyncBeforeProceeding prompts Open Register when register is Closed', (tester) async {
    final mockClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'success': true,
          'terminal_id': 1,
          'business_id': '100',
          'sync_required': false,
          'pending_count': 0,
          'pending_product_ids': [],
          'message': 'Products are up to date.',
          'cashRegister': {
            'isOpen': false,
            'status': 'Closed',
            'shiftId': null,
          },
        }),
        200,
      );
    });

    ProductService.instance.client = mockClient;

    ProductSyncGateResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  result = await checkProductSyncBeforeProceeding(
                    context,
                    actionTitle: 'Kitchen In',
                  );
                },
                child: const Text('Test Kitchen In'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Test Kitchen In'));
    await tester.pumpAndSettle();

    // Setup prompt dialog should be shown
    expect(find.byType(CashRegisterSetupDialog), findsOneWidget);
    expect(find.text('Cash Register Closed'), findsOneWidget);
    expect(find.text(RegisterClosedDialog.setupRequiredMessage), findsOneWidget);

    // Cancel / close dialog
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(result, equals(ProductSyncGateResult.cancelled));
  });

  testWidgets('checkProductSyncBeforeProceeding proceeds when register is Open', (tester) async {
    final mockClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'success': true,
          'terminal_id': 1,
          'business_id': '100',
          'sync_required': false,
          'pending_count': 0,
          'pending_product_ids': [],
          'message': 'Products are up to date.',
          'cashRegister': {
            'isOpen': true,
            'status': 'Open',
            'shiftId': 50,
          },
        }),
        200,
      );
    });

    ProductService.instance.client = mockClient;

    ProductSyncGateResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  result = await checkProductSyncBeforeProceeding(
                    context,
                    actionTitle: 'Complete Order',
                  );
                },
                child: const Text('Test Complete Order'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Test Complete Order'));
    await tester.pumpAndSettle();

    // Dialog should NOT be shown and result should be upToDate
    expect(find.byType(CashRegisterSetupDialog), findsNothing);
    expect(result, equals(ProductSyncGateResult.upToDate));
  });

  testWidgets('checkProductSyncBeforeProceeding shows internet unavailable message without collapsing UI', (tester) async {
    final mockClient = MockClient((request) async {
      throw http.ClientException('Connection refused');
    });

    ProductService.instance.client = mockClient;

    ProductSyncGateResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  result = await checkProductSyncBeforeProceeding(
                    context,
                    actionTitle: 'Kitchen In',
                  );
                },
                child: const Text('Test Kitchen In'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Test Kitchen In'));
    await tester.pumpAndSettle();

    // Non-disruptive snackbar should be displayed
    expect(find.text('Internet connection is unavailable.'), findsOneWidget);
    expect(result, equals(ProductSyncGateResult.cancelled));
  });

  testWidgets('Sidebar displays Open and Close labels without cash amount', (tester) async {
    CashFloatService.instance.isOpen.value = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SidebarWidget(
            selectedSection: PosSection.dashboard,
            isListView: true,
            primarySections: const [PosSection.dashboard],
            bottomSections: const [PosSection.cashDrawer],
            onSectionSelected: (_) {},
            onToggleToList: () {},
            onToggleToGrid: () {},
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Should find 'Close'
    expect(find.text('Close'), findsOneWidget);
    // Should NOT find any currency symbols or 'Open •'
    expect(find.textContaining('Open •'), findsNothing);
    expect(find.textContaining('₹'), findsNothing);

    // Switch register to Open
    CashFloatService.instance.isOpen.value = true;
    await tester.pumpAndSettle();

    // Should find 'Open'
    expect(find.text('Open'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
  });
}
