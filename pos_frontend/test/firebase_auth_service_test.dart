import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/services/auth_service.dart';
import 'package:flutter_frontend/services/account_service.dart';
import 'package:flutter_frontend/constants/app_constants.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 2: Authentication & User Model Tests', () {
    test('UserModel deserializes snake_case legacy payload correctly', () {
      final legacyJson = {
        'id': 101,
        'business_id': '100',
        'customer_id': 'C1001',
        'company_name': 'Tasty Bites Restaurant',
        'owner_name': 'John Doe',
        'username': 'johndoe',
        'email': 'john@example.com',
        'phone': '1234567890',
        'industry': 'Restaurant',
        'role': 'Admin',
        'status': 'Active',
        'created_at': '2026-01-01T00:00:00.000Z',
        'expiration_date': '2027-01-01',
        'license_days_remaining': 72,
      };

      final user = UserModel.fromJson(legacyJson);
      expect(user.id, equals(101));
      expect(user.businessId, equals('100'));
      expect(user.customerId, equals('C1001'));
      expect(user.companyName, equals('Tasty Bites Restaurant'));
      expect(user.ownerName, equals('John Doe'));
      expect(user.username, equals('johndoe'));
      expect(user.email, equals('john@example.com'));
      expect(user.phone, equals('1234567890'));
      expect(user.industry, equals('Restaurant'));
      expect(user.isAdmin, isTrue);
      expect(user.expirationDate, equals('2027-01-01'));
      expect(user.licenseDaysRemaining, equals(72));
    });

    test('UserModel deserializes camelCase Firestore payload correctly', () {
      final firestoreJson = {
        'id': '202',
        'businessId': '555',
        'customerId': 'C5550',
        'companyName': 'Cloud Cafe',
        'ownerName': 'Jane Smith',
        'username': 'janesmith',
        'email': 'jane@cloudcafe.com',
        'phone': '9876543210',
        'industry': 'Cafe',
        'role': 'Staff',
        'status': 'Active',
        'createdAt': '2026-02-15T10:30:00.000Z',
        'expirationDate': '2026-12-31',
        'licenseDaysRemaining': 255,
      };

      final user = UserModel.fromJson(firestoreJson);
      expect(user.id, equals(202));
      expect(user.businessId, equals('555'));
      expect(user.customerId, equals('C5550'));
      expect(user.companyName, equals('Cloud Cafe'));
      expect(user.ownerName, equals('Jane Smith'));
      expect(user.isAdmin, isFalse);
      expect(user.expirationDate, equals('2026-12-31'));
      expect(user.licenseDaysRemaining, equals(255));
    });

    test('UserModel copyWith modifies targeted fields while preserving others', () {
      const original = UserModel(
        id: 10,
        businessId: '100',
        customerId: 'C1000',
        companyName: 'Old Name',
        username: 'admin',
        email: 'admin@pos.com',
        role: 'Admin',
      );

      final updated = original.copyWith(
        companyName: 'New Restaurant Name',
        phone: '555-0199',
      );

      expect(updated.id, equals(10));
      expect(updated.businessId, equals('100'));
      expect(updated.customerId, equals('C1000'));
      expect(updated.companyName, equals('New Restaurant Name'));
      expect(updated.phone, equals('555-0199'));
      expect(updated.email, equals('admin@pos.com'));
      expect(updated.role, equals('Admin'));
    });

    test('AuthService session management persists and clears tokens and user profile', () async {
      SharedPreferences.setMockInitialValues({});

      final auth = AuthService.instance;
      expect(await auth.isLoggedIn(), isFalse);
      expect(await auth.getToken(), isNull);
      expect(await auth.getStoredUser(), isNull);

      const mockUser = UserModel(
        id: 42,
        businessId: '100',
        customerId: 'C1042',
        companyName: 'Burger Hub',
        username: 'burgeradmin',
        email: 'admin@burgerhub.com',
        role: 'Admin',
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefToken, 'mock-jwt-token-xyz');
      await prefs.setString(AppConstants.prefUser, mockUser.toJsonString());

      expect(await auth.isLoggedIn(), isTrue);
      expect(await auth.getToken(), equals('mock-jwt-token-xyz'));
      final stored = await auth.getStoredUser();
      expect(stored, isNotNull);
      expect(stored!.companyName, equals('Burger Hub'));
      expect(stored.customerId, equals('C1042'));

      // Logout clears session
      await auth.logout();
      expect(await auth.isLoggedIn(), isFalse);
      expect(await auth.getToken(), isNull);
      expect(await auth.getStoredUser(), isNull);
    });

    test('AccountService returns cached user when offline', () async {
      const cachedUser = UserModel(
        id: 99,
        businessId: '300',
        customerId: 'C3000',
        companyName: 'Diner Deluxe',
        username: 'dineruser',
        email: 'diner@deluxe.com',
        role: 'Admin',
      );

      SharedPreferences.setMockInitialValues({
        AppConstants.prefUser: cachedUser.toJsonString(),
        AppConstants.prefToken: 'valid-token',
      });

      final accountService = AccountService.instance;
      final result = await accountService.getAccount();

      expect(result['success'], isTrue);
      expect(result['user'], isNotNull);
      final user = result['user'] as UserModel;
      expect(user.companyName, equals('Diner Deluxe'));
      expect(user.businessId, equals('300'));
    });
  });

  group('Phase 2: Security Rules & Composite Indexes Configuration Tests', () {
    test('firestore.rules file exists and contains multi-tenant rules', () {
      final rootDir = Directory.current.parent;
      final rulesFile = File('${rootDir.path}/firestore.rules');
      expect(rulesFile.existsSync(), isTrue, reason: 'firestore.rules should exist at project root');

      final content = rulesFile.readAsStringSync();
      expect(content.contains('belongsToBusiness(businessId)'), isTrue);
      expect(content.contains('match /pos_customers/{customerId}'), isTrue);
      expect(content.contains('match /users/{userId}'), isTrue);
      expect(content.contains('match /businesses/{businessId}'), isTrue);
      expect(content.contains('match /{document=**}'), isTrue);
    });

    test('firestore.indexes.json file exists and defines required composite indexes', () {
      final rootDir = Directory.current.parent;
      final indexesFile = File('${rootDir.path}/firestore.indexes.json');
      expect(indexesFile.existsSync(), isTrue, reason: 'firestore.indexes.json should exist at project root');

      final content = indexesFile.readAsStringSync();
      final Map<String, dynamic> json = jsonDecode(content);
      expect(json.containsKey('indexes'), isTrue);
      final List indexes = json['indexes'] as List;
      expect(indexes.isNotEmpty, isTrue);

      final hasOrderIndex = indexes.any((idx) => idx['collectionGroup'] == 'orders');
      final hasKitchenTicketIndex = indexes.any((idx) => idx['collectionGroup'] == 'kitchen_tickets');
      expect(hasOrderIndex, isTrue);
      expect(hasKitchenTicketIndex, isTrue);
    });

    test('firebase.json connects firestore rules and indexes', () {
      final rootDir = Directory.current.parent;
      final firebaseConfigFile = File('${rootDir.path}/firebase.json');
      expect(firebaseConfigFile.existsSync(), isTrue, reason: 'firebase.json should exist at project root');

      final content = firebaseConfigFile.readAsStringSync();
      final Map<String, dynamic> json = jsonDecode(content);
      expect(json.containsKey('firestore'), isTrue);
      final firestoreConfig = json['firestore'] as Map<String, dynamic>;
      expect(firestoreConfig['rules'], equals('firestore.rules'));
      expect(firestoreConfig['indexes'], equals('firestore.indexes.json'));
    });
  });
}
