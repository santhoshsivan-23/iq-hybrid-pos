import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/dine_in_screen.dart';
import 'package:flutter_frontend/screens/quick_sale_screen.dart';

const _adminUser = UserModel(
  id: 1,
  businessId: '100',
  companyName: 'Test Business',
  username: 'Admin User',
  email: 'admin@test.com',
  phone: '9876543210',
  industry: 'Restaurant',
  role: 'Admin',
);

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      AppConstants.prefToken: 'test-token',
      AppConstants.prefUser: _adminUser.toJsonString(),
    });
  });

  group('Mobile View UI Enhancement - Phase 3: Operational Screens Tests', () {
    testWidgets('QuickSaleScreen on mobile (390px) shows full catalog with floating green cart button', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QuickSaleScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      // Verify floating cart button is rendered
      expect(find.byIcon(Icons.shopping_cart_rounded), findsOneWidget);
      expect(find.text('Cart'), findsOneWidget);

      // Tap floating cart button
      await tester.tap(find.text('Cart'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify mobile cart view opened with Catalog back button
      expect(find.text('Catalog'), findsOneWidget);

      // Tap back button
      await tester.tap(find.text('Catalog'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify returned to catalog
      expect(find.text('Cart'), findsOneWidget);
    });

    testWidgets('DineInScreen on mobile (390px) displays floor section cleanly', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DineInScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      // Verify floor card header and state exist cleanly
      expect(find.text('Floor'), findsOneWidget);
      expect(find.text('No floors available'), findsOneWidget);
    });

    testWidgets('Desktop view (1024px) renders side-by-side layout for QuickSaleScreen', (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QuickSaleScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      // Verify cart panel is visible concurrently alongside catalog (desktop side-by-side)
      expect(find.text('Cart'), findsNothing); // floating cart button hidden on desktop
    });
  });
}
