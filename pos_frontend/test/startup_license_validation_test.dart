import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/login_screen.dart';
import 'package:flutter_frontend/services/auth_service.dart';
import 'package:flutter_frontend/services/startup_license_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('AuthService License Validation Logic', () {
    test('isLicenseExpired returns correct boolean for past, today, future, null', () {
      final now = DateTime.now();
      final todayStr =
          "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

      final pastDate = now.subtract(const Duration(days: 2));
      final pastStr =
          "${pastDate.year}-${pastDate.month.toString().padLeft(2, '0')}-${pastDate.day.toString().padLeft(2, '0')}";

      final futureDate = now.add(const Duration(days: 10));
      final futureStr =
          "${futureDate.year}-${futureDate.month.toString().padLeft(2, '0')}-${futureDate.day.toString().padLeft(2, '0')}";

      // Past date -> expired
      expect(AuthService.instance.isLicenseExpired(pastStr), isTrue);

      // Today's date -> expired (license runs out ON the expiration day)
      expect(AuthService.instance.isLicenseExpired(todayStr), isTrue);

      // Future date -> NOT expired
      expect(AuthService.instance.isLicenseExpired(futureStr), isFalse);

      // Null or empty -> NOT expired
      expect(AuthService.instance.isLicenseExpired(null), isFalse);
      expect(AuthService.instance.isLicenseExpired(''), isFalse);
    });

    test('updateStoredExpirationDate updates prefUser in SharedPreferences', () async {
      final prefs = await SharedPreferences.getInstance();

      // Seed initial user
      final initialUser = const UserModel(
        id: 1,
        businessId: 'BIZ01',
        username: 'admin',
        email: 'admin@iqpos.com',
        role: 'Admin',
        expirationDate: '2026-01-01',
      );
      await prefs.setString(AppConstants.prefUser, initialUser.toJsonString());

      // Update to new expiration date
      await AuthService.instance.updateStoredExpirationDate('2028-12-31', daysRemaining: 770);

      // Verify updated user
      final updatedUser = await AuthService.instance.getStoredUser();
      expect(updatedUser, isNotNull);
      expect(updatedUser!.expirationDate, '2028-12-31');
      expect(updatedUser.licenseDaysRemaining, 770);
      expect(updatedUser.businessId, 'BIZ01');
      expect(updatedUser.username, 'admin');
    });

    test('logout preserves business ID and expiration date for startup validation', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefToken, 'jwt_token_123');

      final user = const UserModel(
        id: 1,
        businessId: 'BIZ01',
        companyName: 'Test Diner',
        username: 'admin',
        email: 'admin@iqpos.com',
        role: 'Admin',
        expirationDate: '2027-05-15',
      );
      await prefs.setString(AppConstants.prefUser, user.toJsonString());

      // Perform logout
      await AuthService.instance.logout();

      // Token is removed -> isLoggedIn is false
      expect(await AuthService.instance.isLoggedIn(), isFalse);

      // Business ID and expiration date are preserved
      final storedUser = await AuthService.instance.getStoredUser();
      expect(storedUser, isNotNull);
      expect(storedUser!.businessId, 'BIZ01');
      expect(storedUser.expirationDate, '2027-05-15');
      expect(storedUser.companyName, 'Test Diner');
    });
  });

  group('StartupLicenseService Validation', () {
    test('detects expired license from stored user', () async {
      final prefs = await SharedPreferences.getInstance();
      final user = const UserModel(
        id: 1,
        businessId: 'BIZ01',
        companyName: 'Test Diner',
        username: 'admin',
        email: 'admin@iqpos.com',
        role: 'Admin',
        expirationDate: '2020-01-01', // Expired in past
      );
      await prefs.setString(AppConstants.prefUser, user.toJsonString());

      final result = await StartupLicenseService.instance.validateStartupLicense();
      expect(result.isExpired, isTrue);
      expect(result.expirationDate, '2020-01-01');
      expect(result.businessName, 'Test Diner');
    });

    test('detects valid license from stored user', () async {
      final prefs = await SharedPreferences.getInstance();
      final user = const UserModel(
        id: 1,
        businessId: 'BIZ01',
        companyName: 'Test Diner',
        username: 'admin',
        email: 'admin@iqpos.com',
        role: 'Admin',
        expirationDate: '2099-12-31', // Future date
      );
      await prefs.setString(AppConstants.prefUser, user.toJsonString());

      final result = await StartupLicenseService.instance.validateStartupLicense();
      expect(result.isExpired, isFalse);
      expect(result.expirationDate, '2099-12-31');
    });
  });

  group('LoginScreen License State UI', () {
    testWidgets('displays license expired banner and disabled login button when expired', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final user = const UserModel(
        id: 1,
        businessId: 'BIZ01',
        companyName: 'Test Restaurant',
        username: 'owner',
        email: 'owner@test.com',
        role: 'Admin',
        expirationDate: '2020-01-01', // Expired
      );
      await prefs.setString(AppConstants.prefUser, user.toJsonString());

      await tester.pumpWidget(
        const MaterialApp(
          home: LoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Check banner and button text
      expect(find.text('License Expired'), findsWidgets);
      expect(find.textContaining('Login is prevented until the license is renewed'), findsOneWidget);
    });

    testWidgets('displays normal sign in button when license is valid', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final user = const UserModel(
        id: 1,
        businessId: 'BIZ01',
        companyName: 'Test Restaurant',
        username: 'owner',
        email: 'owner@test.com',
        role: 'Admin',
        expirationDate: '2099-12-31', // Valid
      );
      await prefs.setString(AppConstants.prefUser, user.toJsonString());

      await tester.pumpWidget(
        const MaterialApp(
          home: LoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Normal Sign In button is present
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('License Expired — Login Disabled'), findsNothing);
    });
  });
}
