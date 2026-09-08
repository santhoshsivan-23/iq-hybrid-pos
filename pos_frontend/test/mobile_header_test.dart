import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/constants/pos_sections.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/widgets/app_header.dart';

const _user = UserModel(
  id: 1,
  businessId: '100',
  companyName: 'Chili Restaurant',
  username: 'Sarah Jenkins',
  email: 'sarah@chili.test',
  phone: '9876543210',
  industry: 'Restaurant',
  role: 'Admin',
);

Future<void> _pumpHeader(
  WidgetTester tester, {
  PosSection active = PosSection.quickSale,
  ValueChanged<PosSection>? onSelected,
  Size size = const Size(1400, 800),
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      routes: {
        '/login': (_) => const Scaffold(body: Text('LOGIN SCREEN')),
      },
      home: Scaffold(
        body: Column(
          children: [
            AppHeader(
              activeSection: active,
              onSectionSelected: onSelected ?? (_) {},
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'test-token',
      AppConstants.prefUser: _user.toJsonString(),
    });
  });

  group('Mobile View UI Enhancement - Phase 1: Mobile Top Header Tests', () {
    testWidgets('Desktop/Tablet view (1200px) displays full header with wordmark, clock, settings, logout, notification, and profile', (tester) async {
      await _pumpHeader(tester, size: const Size(1200, 800));

      expect(find.text('IQ POS'), findsOneWidget);
      expect(find.text('Point of Sale'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Logout'), findsOneWidget);
      expect(find.byIcon(Icons.account_circle_outlined), findsOneWidget);
    });

    testWidgets('Mobile view (390px) displays dedicated mobile top header with logo on left, logout and profile on right', (tester) async {
      await _pumpHeader(tester, size: const Size(390, 844));

      // Left side: IQ Logo Image exists
      expect(find.byType(Image), findsOneWidget);

      // Wordmark, subtitle, and clock are NOT displayed
      expect(find.text('IQ POS'), findsNothing);
      expect(find.text('Point of Sale'), findsNothing);

      // Right side: Logout Icon and Profile Icon exist
      expect(find.byIcon(Icons.logout_rounded), findsOneWidget);
      expect(find.byIcon(Icons.account_circle_outlined), findsOneWidget);

      // Labels "Logout" and "Settings" are hidden on mobile header
      expect(find.text('Logout'), findsNothing);
      expect(find.text('Settings'), findsNothing);
    });
  });
}
