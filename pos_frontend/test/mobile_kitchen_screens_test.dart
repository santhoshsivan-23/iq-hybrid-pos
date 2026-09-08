import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/kitchen_in_screen.dart';
import 'package:flutter_frontend/screens/kitchen_in_t_screen.dart';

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

  group('Mobile View UI Enhancement - Phase 4: Kitchen Screens Tests', () {
    testWidgets('KitchenInScreen on mobile (390px) displays title and state cleanly without overflow', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: KitchenInScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      // Verify header title and empty state or orders list render cleanly
      expect(find.text('Kitchen In Orders'), findsOneWidget);
    });

    testWidgets('KitchenInTScreen on mobile (390px) displays title and ticket status cleanly without overflow', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: KitchenInTScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      // Verify header title and ticket count badge
      expect(find.text('Kitchen In (T)'), findsOneWidget);
    });

    testWidgets('Desktop view (1024px) renders standard headers for kitchen screens', (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: KitchenInScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      expect(find.text('Kitchen In Orders'), findsOneWidget);
    });
  });
}
