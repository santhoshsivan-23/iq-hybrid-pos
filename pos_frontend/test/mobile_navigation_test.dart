import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/main_screen.dart';
import 'package:flutter_frontend/screens/more_screen.dart';
import 'package:flutter_frontend/widgets/mobile_bottom_nav_bar.dart';
import 'package:flutter_frontend/widgets/sidebar_widget.dart';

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

  group('Mobile View Navigation Enhancement Tests', () {
    testWidgets('Mobile view (390px) hides sidebar and displays bottom navigation bar with 5 items', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: MainScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      // Verify SidebarWidget is HIDDEN on mobile screens (<600px)
      expect(find.byType(SidebarWidget), findsNothing);

      // Verify MobileBottomNavBar is VISIBLE on mobile screens (<600px)
      expect(find.byType(MobileBottomNavBar), findsOneWidget);

      // Verify the 5 bottom navigation items exist
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Quick Sale'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Inventory'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
    });

    testWidgets('MoreScreen displays all secondary section options correctly', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MaterialApp(
          home: MoreScreen(
            currentUser: _adminUser,
            onSectionSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify header title
      expect(find.text('More Options'), findsOneWidget);

      // Verify options visible in the scrollable view
      expect(find.text('Dine In'), findsOneWidget);
      expect(find.text('Kitchen In'), findsOneWidget);
      expect(find.text('Kitchen In (T)'), findsOneWidget);
      expect(find.text('Barcode Scanner'), findsOneWidget);

      // Drag to scroll down and verify lower items
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();

      expect(find.text('Printers'), findsOneWidget);
      expect(find.text('Terminals'), findsOneWidget);
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Analysis'), findsOneWidget);
      expect(find.text('Settings and POS Configuration'), findsOneWidget);
      expect(find.text('Account'), findsOneWidget);
    });

    testWidgets('Desktop view (1024px) displays sidebar and hides bottom navigation bar', (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          home: MainScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));

      // Verify SidebarWidget is VISIBLE on desktop (>=600px)
      expect(find.byType(SidebarWidget), findsOneWidget);

      // Verify MobileBottomNavBar is HIDDEN on desktop (>=600px)
      expect(find.byType(MobileBottomNavBar), findsNothing);
    });
  });
}
