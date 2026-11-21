import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/constants/app_constants.dart';
import 'package:flutter_frontend/data/business_details_sqlite.dart';
import 'package:flutter_frontend/data/floor_table_cache.dart';
import 'package:flutter_frontend/data/floor_table_repository.dart';
import 'package:flutter_frontend/main.dart';
import 'package:flutter_frontend/models/business_module_config.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/app_restart_loading_screen.dart';
import 'package:flutter_frontend/screens/settings_screen.dart';
import 'package:flutter_frontend/services/auth_service.dart';
import 'package:flutter_frontend/services/business_module_service.dart';
import 'package:flutter_frontend/services/settings_service.dart';

Future<void> _noopRestartSequence() async {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late bool syncSettingsCalled;
  late bool posModulesCalled;

  setUp(() async {
    syncSettingsCalled = false;
    posModulesCalled = false;

    BusinessModuleService.instance.setMockConfig(
      BusinessModuleConfig(
        businessId: '001',
        moduleDineIn: true,
        moduleQuickSale: true,
        moduleAnalyticsDashboard: true,
        modulePrinters: true,
        moduleBarcode: true,
        moduleEmailConfiguration: true,
        moduleStockManagement: true,
      ),
    );

    SettingsService.setMockSqliteDb(null);
    SettingsService.instance.resetSyncInFlight();
    FloorTableRepository.instance.cache = InMemoryFloorTableCache();
    BusinessDetailsSqlite.inMemoryOnly = true;

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await prefs.setString(AppConstants.prefToken, 'valid_mock_jwt_token');
    await prefs.setString(
      AppConstants.prefUser,
      jsonEncode(
        UserModel(
          id: 1,
          businessId: '001',
          companyName: 'Test Restaurant',
          username: 'admin001',
          email: 'admin001@example.com',
          role: 'Admin',
        ).toJson(),
      ),
    );
    await prefs.setInt(SettingsService.prefGridColumnsKey, 4);
    await prefs.setDouble(SettingsService.prefTaxKey, 5.0);
    await prefs.setBool(SettingsService.prefRoundOffEnabledKey, true);
    await prefs.setString(SettingsService.prefRoundOffTypeKey, 'Round Up');
    await prefs.setDouble(SettingsService.prefRoundOffValueKey, 0.05);

    final mockHttpClient = MockClient((request) async {
      if (request.url.path.contains('/api/settings/sync')) {
        syncSettingsCalled = true;
        return http.Response(
          jsonEncode({
            'success': true,
            'settings': {
              'tax_percentage': '5.0',
              'product_grid_columns': '4',
              'round_off_enabled': 'true',
              'round_off_type': 'Round Up',
              'round_off_value': '0.05',
            },
            'floors': [],
            'tables': [],
            'payment_methods': [],
            'lan_printers': [],
          }),
          200,
        );
      }
      if (request.url.path.contains('/api/account/modules')) {
        posModulesCalled = true;
        return http.Response(
          jsonEncode({
            'success': true,
            'business': {
              'id': 1,
              'business_id': '001',
              'company_name': 'Test Restaurant',
              'username': 'admin001',
              'email': 'admin001@example.com',
              'phone': '1234567890',
              'industry': 'Hospitality',
              'status': 'Active',
            },
            'super_admin_permissions': {
              'module_dine_in': true,
              'module_quick_sale': true,
              'module_analytics_dashboard': true,
              'module_printers': true,
              'module_barcode': true,
              'module_email_configuration': true,
              'module_stock_management': true,
            },
            'customer_selections': {
              'module_dine_in': true,
              'module_quick_sale': true,
              'module_analytics_dashboard': true,
              'module_printers': true,
              'module_barcode': true,
              'module_email_configuration': true,
              'module_stock_management': true,
            },
            'effective_modules': {
              'module_dine_in': true,
              'module_quick_sale': true,
              'module_analytics_dashboard': true,
              'module_printers': true,
              'module_barcode': true,
              'module_email_configuration': true,
              'module_stock_management': true,
            },
          }),
          200,
        );
      }
      return http.Response('{"success": true}', 200);
    });

    SettingsService.instance.client = mockHttpClient;
    BusinessModuleService.instance.client = mockHttpClient;
  });

  tearDown(() {
    BusinessModuleService.instance.resetToDefault();
    BusinessDetailsSqlite.inMemoryOnly = false;
  });

  Future<void> settle(WidgetTester tester, {int ticks = 15}) async {
    await tester.pump();
    for (var i = 0; i < ticks; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    tester.takeException();
  }

  group('Settings & POS Configuration – Restart Button Implementation', () {
    testWidgets(
      'Requirement 1 & 2: Removes "Changes in each category save independently" and adds Restart button',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SettingsScreen(),
            ),
          ),
        );
        await settle(tester);

        // 1. Verify "Changes in each category save independently" section is removed
        expect(find.text('Changes in each category save independently.'), findsNothing);
        expect(find.textContaining('save independently', findRichText: true), findsNothing);

        // 2. Verify Restart button is present in its place
        final restartBtn = find.byKey(const ValueKey('restart_app_button'));
        expect(restartBtn, findsOneWidget);
        expect(find.text('Restart'), findsWidgets);
        expect(find.byIcon(Icons.restart_alt_rounded), findsWidgets);
      },
    );

    testWidgets(
      'Clicking Restart button opens confirmation dialog and Cancel dismisses it',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SettingsScreen(),
            ),
          ),
        );
        await settle(tester);

        final restartBtn = find.byKey(const ValueKey('restart_app_button'));
        await tester.tap(restartBtn);
        await tester.pumpAndSettle();

        // Confirmation dialog is shown
        expect(find.text('Restart Application'), findsOneWidget);
        expect(
          find.text(
            'Are you sure you want to restart the application? The app will completely reinitialize all components, synchronize settings & modules, and return to the Login screen.',
          ),
          findsOneWidget,
        );

        // Verify compact dialog card width (constrained to maxWidth 400)
        final dialogCardFinder = find.byKey(const ValueKey('restart_confirmation_card'));
        expect(dialogCardFinder, findsOneWidget);
        final cardBox = tester.renderObject(dialogCardFinder) as RenderBox;
        expect(cardBox.size.width, lessThanOrEqualTo(400.0));

        // Tap Cancel
        final cancelBtn = find.byKey(const ValueKey('cancel_restart_button'));
        expect(cancelBtn, findsOneWidget);
        await tester.tap(cancelBtn);
        await tester.pumpAndSettle();

        // Dialog is closed, settings screen remains
        expect(find.text('Restart Application'), findsNothing);
        expect(find.byKey(const ValueKey('restart_app_button')), findsOneWidget);
      },
    );

    testWidgets(
      'Requirement 3: AppRestartLoadingScreen displays white screen, app logo, and loader',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: AppRestartLoadingScreen(
              minDisplayDuration: Duration(milliseconds: 500),
              onRestartSequence: _noopRestartSequence,
            ),
          ),
        );
        await tester.pump();

        // 1. Scaffold background color is pure white
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.backgroundColor, equals(Colors.white));

        // 2. Application logo is displayed
        final logoFinder = find.byKey(const ValueKey('restart_app_logo'));
        expect(logoFinder, findsOneWidget);
        final imageFinder = find.byType(Image);
        expect(imageFinder, findsOneWidget);
        final imageWidget = tester.widget<Image>(imageFinder);
        expect(imageWidget.image, isA<AssetImage>());
        final assetImage = imageWidget.image as AssetImage;
        expect(assetImage.assetName, equals('assets/images/IQ.png'));

        // 3. Loader is displayed below the logo
        final loaderFinder = find.byKey(const ValueKey('restart_app_loader'));
        expect(loaderFinder, findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        // Allow restart sequence to complete
        await tester.pump(const Duration(milliseconds: 600));
        await settle(tester);
      },
    );

    testWidgets(
      'Requirement 3 & Expected Behaviour: Calls Sync Settings API and POS Modules API, tears down session, and navigates to Login',
      (tester) async {
        bool navigatedToLogin = false;

        await tester.pumpWidget(
          MaterialApp(
            initialRoute: '/restart',
            routes: {
              '/restart': (_) => AppRestartLoadingScreen(
                    minDisplayDuration: Duration.zero,
                    onComplete: () {
                      navigatedToLogin = true;
                    },
                  ),
              '/login': (_) => const Scaffold(
                    body: Text('Login Screen Landmark'),
                  ),
            },
          ),
        );

        // Let the asynchronous restart sequence run
        await settle(tester, ticks: 25);

        // 1. Both Sync Settings API and POS Modules API were called as part of startup
        expect(syncSettingsCalled, isTrue, reason: 'Sync Settings API must be called');
        expect(posModulesCalled, isTrue, reason: 'POS Modules API must be called');

        // 2. Auth token and stored session were cleared
        final isLoggedIn = await AuthService.instance.isLoggedIn();
        expect(isLoggedIn, isFalse, reason: 'Session must be logged out for clean login start');

        // 3. Completed restart callback / navigation reached
        expect(navigatedToLogin, isTrue);
      },
    );

    testWidgets(
      'RestartWidget completely rebuilds application tree and resets to specified route',
      (tester) async {
        late BuildContext capturedContext;

        await tester.pumpWidget(
          RestartWidget(
            initialRoute: '/main',
            builder: (route) => MaterialApp(
              initialRoute: route,
              routes: {
                '/main': (ctx) {
                  capturedContext = ctx;
                  return const Scaffold(body: Text('Main Screen'));
                },
                '/login': (_) => const Scaffold(body: Text('Fresh Login Screen')),
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Main Screen'), findsOneWidget);
        expect(find.text('Fresh Login Screen'), findsNothing);

        // Trigger complete application restart via RestartWidget
        RestartWidget.restartApp(capturedContext, nextRoute: '/login');
        await tester.pumpAndSettle();

        // Previous tree is completely discarded, Fresh Login Screen is mounted
        expect(find.text('Main Screen'), findsNothing);
        expect(find.text('Fresh Login Screen'), findsOneWidget);
      },
    );

    testWidgets(
      'RestartWidget resets POSApp.navigatorKey and rebuilds tree without getting stuck',
      (tester) async {
        late BuildContext capturedContext;

        await tester.pumpWidget(
          RestartWidget(
            initialRoute: '/main',
            builder: (route) => MaterialApp(
              navigatorKey: POSApp.navigatorKey,
              initialRoute: route,
              routes: {
                '/main': (ctx) {
                  capturedContext = ctx;
                  return const Scaffold(body: Text('Main Workspace'));
                },
                '/login': (_) => const Scaffold(body: Text('Brand New Login Screen')),
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        final initialKey = POSApp.navigatorKey;
        expect(find.text('Main Workspace'), findsOneWidget);

        // Call restartApp
        RestartWidget.restartApp(capturedContext, nextRoute: '/login');
        await tester.pumpAndSettle();

        // Verify navigator key was reset to a fresh instance
        expect(POSApp.navigatorKey, isNot(same(initialKey)));

        // Verify new route is properly mounted
        expect(find.text('Main Workspace'), findsNothing);
        expect(find.text('Brand New Login Screen'), findsOneWidget);
      },
    );
  });
}
