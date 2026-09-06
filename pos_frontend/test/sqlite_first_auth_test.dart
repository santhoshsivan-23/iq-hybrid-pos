import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_frontend/data/database_service.dart';
import 'package:flutter_frontend/services/auth_service.dart';
import 'package:flutter_frontend/services/firestore_license_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  late Database db;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            business_id TEXT,
            company_name TEXT,
            customer_id TEXT,
            owner_name TEXT,
            username TEXT NOT NULL,
            email TEXT NOT NULL,
            phone TEXT,
            password TEXT NOT NULL,
            industry TEXT,
            role TEXT DEFAULT 'Admin',
            status TEXT DEFAULT 'Active',
            expiration_date TEXT,
            created_at TEXT,
            updated_at TEXT
          )
        ''');

        await d.execute('''
          CREATE TABLE settings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            setting_key TEXT UNIQUE NOT NULL,
            setting_value TEXT NOT NULL
          )
        ''');

        await d.execute('''
          CREATE TABLE terminals (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            business_id TEXT NOT NULL DEFAULT '100',
            terminal_name TEXT NOT NULL,
            terminal_code TEXT NOT NULL,
            terminal_type TEXT NOT NULL DEFAULT 'Sub',
            status TEXT NOT NULL DEFAULT 'Active',
            print_receipt INTEGER NOT NULL DEFAULT 1,
            ip_address TEXT,
            created_by INTEGER,
            created_at TEXT,
            updated_at TEXT,
            UNIQUE (business_id, terminal_code)
          )
        ''');

        await d.execute('''
          CREATE TABLE orders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            order_number TEXT NOT NULL,
            grand_total REAL NOT NULL
          )
        ''');
        await d.execute("INSERT INTO orders (id, order_number, grand_total) VALUES (1, 'ORD-001', 500.0)");
      },
    );

    DatabaseService.setMockDatabase(db);
  });

  tearDown(() async {
    DatabaseService.setMockDatabase(null);
    await db.close();
  });

  group('SQLite-First Auth & Expiration Unit Tests', () {
    test('checkLocalUser returns local user when present, null when absent', () async {
      final userBefore = await AuthService.instance.checkLocalUser('admin');
      expect(userBefore, isNull);

      await db.execute('''
        INSERT INTO users (id, business_id, company_name, customer_id, username, email, password, expiration_date)
        VALUES (1, '100', 'Test Cafe', 'C1001', 'admin', 'admin@test.com', 'admin123', '2099-12-31')
      ''');

      final userAfterUsername = await AuthService.instance.checkLocalUser('admin');
      expect(userAfterUsername, isNotNull);
      expect(userAfterUsername!['username'], equals('admin'));

      final userAfterEmail = await AuthService.instance.checkLocalUser('admin@test.com');
      expect(userAfterEmail, isNotNull);
      expect(userAfterEmail!['customer_id'], equals('C1001'));
    });

    test('validateLocalPassword handles plain text and SHA-256 passwords correctly', () {
      final plainUserRow = {'password': 'secretPassword'};
      expect(AuthService.instance.validateLocalPassword(plainUserRow, 'secretPassword'), isTrue);
      expect(AuthService.instance.validateLocalPassword(plainUserRow, 'wrongPassword'), isFalse);

      final hashedPass = FirestoreLicenseService.instance.hashPassword('secretPassword');
      final hashedUserRow = {'password': hashedPass};
      expect(AuthService.instance.validateLocalPassword(hashedUserRow, 'secretPassword'), isTrue);
      expect(AuthService.instance.validateLocalPassword(hashedUserRow, 'wrongPassword'), isFalse);
    });

    test('checkExpiration correctly identifies active vs expired accounts', () {
      final validUser = {'expiration_date': '2099-12-31'};
      final expiredUser = {'expiration_date': '2025-01-01'};
      final nullExpUser = {'expiration_date': null};

      expect(AuthService.instance.checkExpiration(validUser)['isExpired'], isFalse);
      expect(AuthService.instance.checkExpiration(expiredUser)['isExpired'], isTrue);
      expect(AuthService.instance.checkExpiration(nullExpUser)['isExpired'], isFalse);
    });

    test('Local user login succeeds when active without hitting Firestore', () async {
      await db.execute('''
        INSERT INTO users (id, business_id, company_name, customer_id, username, email, password, status, expiration_date)
        VALUES (1, '100', 'IQ Test Restaurant', 'C1001', 'john_doe', 'john@iqpos.local', 'pass123', 'Active', '2099-12-31')
      ''');

      final result = await AuthService.instance.login(
        emailOrUsername: 'john_doe',
        password: 'pass123',
      );

      expect(result['success'], isTrue);
      expect(result['token'], startsWith('offline_token_1_'));
      expect(result['user']['username'], equals('john_doe'));
    });

    test('Expired user login returns LICENSE_EXPIRED without deleting any local SQLite data', () async {
      await db.execute('''
        INSERT INTO users (id, business_id, company_name, customer_id, username, email, password, status, expiration_date)
        VALUES (1, '100', 'IQ Test Restaurant', 'C1001', 'john_doe', 'john@iqpos.local', 'pass123', 'Active', '2025-01-01')
      ''');

      final result = await AuthService.instance.login(
        emailOrUsername: 'john_doe',
        password: 'pass123',
      );

      expect(result['success'], isFalse);
      expect(result['code'], equals('LICENSE_EXPIRED'));
      expect(result['customer_id'], equals('C1001'));
      expect(result['expiration_date'], equals('2025-01-01'));

      // Check SQLite user & order records are 100% PRESERVED
      final userCount = Sqflite.firstIntValue(await db.rawQuery("SELECT COUNT(*) FROM users WHERE username = 'john_doe'")) ?? 0;
      final orderCount = Sqflite.firstIntValue(await db.rawQuery("SELECT COUNT(*) FROM orders")) ?? 0;

      expect(userCount, equals(1));
      expect(orderCount, equals(1));
    });

    test('License renewal updates expiration_date in SQLite enabling user login again', () async {
      await db.execute('''
        INSERT INTO users (id, business_id, company_name, customer_id, username, email, password, status, expiration_date)
        VALUES (1, '100', 'IQ Test Restaurant', 'C1001', 'john_doe', 'john@iqpos.local', 'pass123', 'Active', '2025-01-01')
      ''');

      // First login fails with LICENSE_EXPIRED
      final res1 = await AuthService.instance.login(
        emailOrUsername: 'john_doe',
        password: 'pass123',
      );
      expect(res1['code'], equals('LICENSE_EXPIRED'));

      // Simulate renewal approval by updating SQLite expiration_date to 2099-12-31
      await AuthService.instance.updateUserExpirationInSqlite(
        customerId: 'C1001',
        newExpirationDate: '2099-12-31',
      );

      // Verify expiration date updated in SQLite
      final userRow = await db.query('users', where: 'customer_id = ?', whereArgs: ['C1001']);
      expect(userRow.first['expiration_date'], equals('2099-12-31'));

      // Second login succeeds immediately!
      final res2 = await AuthService.instance.login(
        emailOrUsername: 'john_doe',
        password: 'pass123',
      );
      expect(res2['success'], isTrue);
      expect(res2['user']['customer_id'], equals('C1001'));
    });

    test('First-time login checks Firestore when absent in SQLite, syncs to SQLite on success', () async {
      // Mock Firestore REST response returning customer C9999
      FirestoreLicenseService.instance.client = MockClient((request) async {
        final hashed = FirestoreLicenseService.instance.hashPassword('secret123');
        return http.Response('''[
          {
            "document": {
              "name": "projects/iq-vision/databases/(default)/documents/pos_customers/C9999",
              "fields": {
                "customerId": {"stringValue": "C9999"},
                "businessName": {"stringValue": "New Remote Cafe"},
                "ownerName": {"stringValue": "Remote Owner"},
                "username": {"stringValue": "remote_user"},
                "email": {"stringValue": "remote@test.com"},
                "passwordHash": {"stringValue": "$hashed"},
                "status": {"stringValue": "Accepted"},
                "expirationDate": {"stringValue": "2099-12-31"}
              }
            }
          }
        ]''', 200);
      });

      // Local SQLite starts empty of users
      final userBefore = await db.query('users');
      expect(userBefore, isEmpty);

      final result = await AuthService.instance.login(
        emailOrUsername: 'remote_user',
        password: 'secret123',
      );

      expect(result['success'], isTrue);
      expect(result['user']['customer_id'], equals('C9999'));

      // Verify user was synced into local SQLite
      final userInSqlite = await db.query('users', where: 'username = ?', whereArgs: ['remote_user']);
      expect(userInSqlite, isNotEmpty);
      expect(userInSqlite.first['company_name'], equals('New Remote Cafe'));

      // Verify second login uses SQLite directly (even if client fails)
      FirestoreLicenseService.instance.client = MockClient((request) async {
        return http.Response('Server Error', 500);
      });

      final secondLoginResult = await AuthService.instance.login(
        emailOrUsername: 'remote_user',
        password: 'secret123',
      );
      expect(secondLoginResult['success'], isTrue);
    });

    test('First-time login returns REGISTRATION_REQUIRED when user is not found in Firestore', () async {
      // Mock Firestore returning empty runQuery response
      FirestoreLicenseService.instance.client = MockClient((request) async {
        return http.Response('[]', 200);
      });

      final result = await AuthService.instance.login(
        emailOrUsername: 'unknown_user',
        password: 'somepassword',
      );

      expect(result['success'], isFalse);
      expect(result['code'], equals('REGISTRATION_REQUIRED'));
      expect(result['message'], contains('Registration is required'));
    });
  });
}
