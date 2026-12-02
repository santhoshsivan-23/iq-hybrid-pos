@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_frontend/data/product_cache.dart';
import 'package:flutter_frontend/data/product_repository.dart';
import 'package:flutter_frontend/models/business_module_config.dart';
import 'package:flutter_frontend/models/terminal_model.dart';
import 'package:flutter_frontend/models/user_model.dart';
import 'package:flutter_frontend/screens/main_screen.dart';
import 'package:flutter_frontend/screens/pdf_viewer_screen.dart';
import 'package:flutter_frontend/screens/reports_screen.dart';
import 'package:flutter_frontend/services/business_module_service.dart';
import 'package:flutter_frontend/services/export_storage.dart';
import 'package:flutter_frontend/services/notification_center.dart';
import 'package:flutter_frontend/services/notification_sound.dart';
import 'package:flutter_frontend/services/report_service.dart';
import 'package:flutter_frontend/services/settings_service.dart';
import 'package:flutter_frontend/services/socket_service.dart';
import 'package:flutter_frontend/services/terminal_service.dart';
import 'package:flutter_frontend/services/today_report_background_service.dart';
import 'package:flutter_frontend/services/today_report_storage.dart';

Map<String, dynamic> _sampleSummaryPayload({
  double grossSales = 1234.50,
  double totalCollection = 1300.00,
  String? shiftNumber,
}) {
  return {
    'shift_number': shiftNumber ?? 'SHIFT-BG',
    'opened_at': '2026-01-01 09:00:00',
    'closed_at': '2026-01-15 23:00:00',
    'cashier': 'admin',
    'is_todays_report': true,
    'order_count': 42,
    'cash_sales': totalCollection,
    'card_sales': 0.0,
    'upi_sales': 0.0,
    'other_sales': 0.0,
    'other_payment_methods': const [],
    'credits': 0.0,
    'total_credits_sales': 0.0,
    'cash_refunds': 0.0,
    'non_cash_refunds': 0.0,
    'total_refunds': 0.0,
    'gross_sales': grossSales,
    'net_sales': grossSales,
    'gst': 65.50,
    'discount': 0.0,
    'total_collection': totalCollection,
    'z_report_revenue': {
      'gross_sales': grossSales,
      'discount': 0.0,
      'coupons': 0.0,
      'gst': 65.50,
      'net_sales': grossSales,
      'total_collection': totalCollection,
      'tax_breakdown': [
        {'tax_name': 'GST 5%', 'tax_rate': 5.0, 'tax_amount': 65.50},
      ],
      'coupon_breakdown': {
        'discount_items': const [],
        'total_coupon_discount': 0.0,
        'promo_code_items': const [],
        'total_coupon_promo_code': 0.0,
        'voucher_items': const [],
        'total_coupon_voucher': 0.0,
        'total_coupons': 0.0,
      },
    },
    'expected_cash': totalCollection,
    'actual_cash': totalCollection,
    'discrepancy': 0.0,
  };
}

Map<String, dynamic> _sampleTodayEndpointPayload({double grossSales = 500.0}) {
  final today = ReportService.formatLocalDate(DateTime.now());
  return {
    'success': true,
    'date': today,
    'summary': _sampleSummaryPayload(
      grossSales: grossSales,
      totalCollection: grossSales + 65.50,
      shiftNumber: 'TODAY-$today',
    ),
  };
}

Future<void> _pumpFrames(WidgetTester tester, {int count = 12}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tapAndFlushIo(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _pumpFrames(tester, count: 4);
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 30));
  }
  await _pumpFrames(tester, count: 4);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late ByteData fallbackFontData;
  late ByteData mockedManifestBin;
  late String mockedManifestJson;
  final mockedFontAssetKeys = <String>{};

  late Directory tempRoot;
  late http.Client originalReportClient;
  late http.Client originalBgClient;
  late Duration originalPollInterval;

  setUpAll(() async {
    ByteData? loadUnitTestAssetFromDisk(String key) {
      final f = File(p.join(Directory.current.path, 'build', 'unit_test_assets', key));
      if (!f.existsSync()) return null;
      return ByteData.sublistView(f.readAsBytesSync());
    }

    ByteData? loadRobotoFromFlutterSdk() {
      Directory? dir = File(Platform.resolvedExecutable).parent;
      for (var i = 0; i < 8 && dir != null; i++) {
        final candidate = File(p.join(
          dir.path,
          'artifacts',
          'material_fonts',
          'roboto-regular.ttf',
        ));
        if (candidate.existsSync()) {
          return ByteData.sublistView(candidate.readAsBytesSync());
        }
        final cacheCandidate = File(p.join(
          dir.path,
          'bin',
          'cache',
          'artifacts',
          'material_fonts',
          'roboto-regular.ttf',
        ));
        if (cacheCandidate.existsSync()) {
          return ByteData.sublistView(cacheCandidate.readAsBytesSync());
        }
        dir = dir.parent;
      }
      const fallbackPath = r'C:\flutter\bin\cache\artifacts\material_fonts\roboto-regular.ttf';
      final f = File(fallbackPath);
      if (f.existsSync()) {
        return ByteData.sublistView(f.readAsBytesSync());
      }
      return null;
    }

    fallbackFontData = loadRobotoFromFlutterSdk() ??
        loadUnitTestAssetFromDisk('fonts/MaterialIcons-Regular.otf') ??
        await rootBundle.load('fonts/MaterialIcons-Regular.otf');

    final existingBin = loadUnitTestAssetFromDisk('AssetManifest.bin') ??
        await rootBundle.load('AssetManifest.bin');
    final decodedManifest =
        (const StandardMessageCodec().decodeMessage(existingBin) as Map<Object?, Object?>?) ??
            <Object?, Object?>{};
    final manifestMap = <Object?, Object?>{...decodedManifest};

    const weights = [
      'Thin',
      'ExtraLight',
      'Light',
      'Regular',
      'Medium',
      'SemiBold',
      'Bold',
      'ExtraBold',
      'Black',
    ];
    for (final family in const ['Inter', 'RobotoMono', 'Roboto Mono']) {
      for (final w in weights) {
        for (final suffix in const ['', 'Italic']) {
          final part = suffix.isEmpty ? w : (w == 'Regular' ? 'Italic' : '$w$suffix');
          final assetKey = 'assets/google_fonts/$family-$part.ttf';
          mockedFontAssetKeys.add(assetKey);
          manifestMap[assetKey] = <Object?>[
            <Object?, Object?>{'asset': assetKey},
          ];
        }
      }
    }

    mockedManifestBin = const StandardMessageCodec().encodeMessage(manifestMap)!;
    mockedManifestJson = jsonEncode({
      for (final entry in manifestMap.entries)
        entry.key.toString(): [entry.key.toString()],
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (ByteData? message) async {
      if (message == null) return null;
      final key = utf8.decode(
        message.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes),
      );
      if (key == 'AssetManifest.bin') {
        return ByteData.sublistView(mockedManifestBin.buffer.asUint8List(
          mockedManifestBin.offsetInBytes,
          mockedManifestBin.lengthInBytes,
        ));
      }
      if (key == 'AssetManifest.json') {
        return ByteData.sublistView(Uint8List.fromList(utf8.encode(mockedManifestJson)));
      }
      if (mockedFontAssetKeys.contains(key)) {
        return ByteData.sublistView(fallbackFontData.buffer.asUint8List(
          fallbackFontData.offsetInBytes,
          fallbackFontData.lengthInBytes,
        ));
      }
      return loadUnitTestAssetFromDisk(key);
    });

    for (final channelName in const [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channelName), (call) async {
        return null;
      });
    }
  });

  setUp(() async {
    tempRoot = Directory.systemTemp.createTempSync('pos_today_bg_test_');
    ExportStorage.rootOverride = tempRoot.path;

    originalReportClient = ReportService.instance.client;
    originalBgClient = TodayReportBackgroundService.instance.client;
    originalPollInterval = TodayReportBackgroundService.instance.pollInterval;
    TodayReportBackgroundService.instance.reset(notify: false);

    SettingsService.setMockSqliteDb(null);
    ProductRepository.instance.cache = InMemoryProductCache();
    const mockUser = UserModel(
      id: 1,
      businessId: '001',
      username: 'admin',
      email: 'admin@pos.com',
      role: 'Admin',
    );
    SharedPreferences.setMockInitialValues({
      SettingsService.prefGridColumnsKey: 4,
      SettingsService.prefTaxKey: 5.0,
      'auth_user': mockUser.toJsonString(),
      'auth_token': 'mock_token',
    });

    BusinessModuleService.instance.setMockConfig(
      BusinessModuleConfig(
        businessId: '001',
        moduleDineIn: true,
        moduleQuickSale: true,
        modulePrinters: true,
        moduleBarcode: true,
        updatedAt: DateTime.now(),
      ),
    );
    await TerminalService.instance.selectTerminal(
      const TerminalModel(
        id: 1,
        businessId: '001',
        terminalName: 'Counter 1',
        terminalCode: 'T-01',
        terminalType: TerminalModel.typePrimary,
        status: 'Active',
      ),
    );

    NotificationSound.instance.playOverride = null;
    NotificationCenter.instance.stop();
    NotificationCenter.instance.clear();
  });

  tearDown(() {
    ReportService.instance.client = originalReportClient;
    TodayReportBackgroundService.instance.client = originalBgClient;
    TodayReportBackgroundService.instance.pollInterval = originalPollInterval;
    TodayReportBackgroundService.instance.reset(notify: false);
    BusinessModuleService.instance.resetToDefault();
    NotificationSound.instance.playOverride = null;
    NotificationCenter.instance.stop();
    NotificationCenter.instance.clear();
    ExportStorage.rootOverride = null;
    try {
      tempRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('Smart Ordering Notification Sound & NotificationCenter', () {
    test('plays notification sound for Smart Ordering orders and keeps Sub-Terminal sound active', () async {
      var soundCount = 0;
      NotificationSound.instance.playOverride = () async {
        soundCount += 1;
      };
      await NotificationCenter.instance.start();

      // 1. Standard Smart Ordering order event
      SocketService.instance.emitOrderCreatedForTest(
        OrderEvent(
          orderId: 501,
          orderNumber: 'ORD-SO-501',
          terminalId: null,
          terminalName: '',
          terminalType: 'SmartOrdering',
          orderSource: 'Smart Ordering',
          orderType: 'DineIn',
          orderStatus: 'Pending',
          tableId: 4,
          tableName: 'Table 4',
          customerName: 'Alice',
          username: 'Smart Ordering',
          itemCount: 3,
          grandTotal: 450.0,
          receivedAt: DateTime.now(),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(soundCount, 1);
      expect(NotificationCenter.instance.items.length, 1);
      expect(NotificationCenter.instance.items.first.terminalName, 'Smart Ordering');
      expect(NotificationCenter.instance.unreadCount, 1);

      // 2. Underscore / mixed-case Smart Ordering event
      SocketService.instance.emitOrderCreatedForTest(
        OrderEvent(
          orderId: 502,
          orderNumber: 'ORD-SO-502',
          terminalId: null,
          terminalName: 'Smart Ordering',
          terminalType: 'smart_ordering',
          orderSource: 'smart_ordering',
          orderType: 'Takeaway',
          orderStatus: 'Preparing',
          tableId: null,
          tableName: null,
          customerName: 'Bob',
          username: null,
          itemCount: 1,
          grandTotal: 150.0,
          receivedAt: DateTime.now(),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(soundCount, 2);

      // 3. Cancelled Smart Ordering order should NOT play new order sound
      SocketService.instance.emitOrderCreatedForTest(
        OrderEvent(
          orderId: 503,
          orderNumber: 'ORD-SO-503',
          terminalId: null,
          terminalName: 'Smart Ordering',
          terminalType: 'SmartOrdering',
          orderSource: 'Smart Ordering',
          orderType: 'DineIn',
          orderStatus: 'Cancelled',
          tableId: 4,
          tableName: 'Table 4',
          customerName: null,
          username: null,
          itemCount: 1,
          grandTotal: 100.0,
          receivedAt: DateTime.now(),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(soundCount, 2);

      // 4. Regular Primary terminal event must NOT trigger sound
      SocketService.instance.emitOrderCreatedForTest(
        OrderEvent(
          orderId: 504,
          orderNumber: 'ORD-PRI-504',
          terminalId: 1,
          terminalName: 'Counter 1',
          terminalType: 'Primary',
          orderSource: 'POS',
          orderType: 'QuickSale',
          orderStatus: 'Completed',
          tableId: null,
          tableName: null,
          customerName: null,
          username: 'admin',
          itemCount: 1,
          grandTotal: 200.0,
          receivedAt: DateTime.now(),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(soundCount, 2);

      // 5. Sub-Terminal event continues to trigger notification sound
      SocketService.instance.emitOrderCreatedForTest(
        OrderEvent(
          orderId: 505,
          orderNumber: 'ORD-SUB-505',
          terminalId: 2,
          terminalName: 'Tablet 1',
          terminalType: 'Sub',
          orderSource: 'POS',
          orderType: 'DineIn',
          orderStatus: 'Pending',
          tableId: 2,
          tableName: 'T2',
          customerName: null,
          username: 'waiter',
          itemCount: 2,
          grandTotal: 320.0,
          receivedAt: DateTime.now(),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(soundCount, 3);
      expect(NotificationCenter.instance.unreadCount, 3);
    });
  });

  group('TodayReportStorage Local Persistence Rules', () {
    test('creates IQ POS/Reports, preserves older timestamped PDFs, and clears only Latest_Report_Data.json', () async {
      final reportsDir = await TodayReportStorage.instance.resolveReportsDirectory();
      expect(reportsDir.existsSync(), isFalse);

      final first = await TodayReportStorage.instance.saveGeneratedReport(
        jobId: 10,
        startDate: '2026-01-01',
        endDate: '2026-01-15',
        pdfBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 1]),
        summary: _sampleSummaryPayload(grossSales: 1111.0, totalCollection: 1200.0),
        timestamp: DateTime(2026, 2, 1, 10, 0, 0),
      );

      expect(reportsDir.existsSync(), isTrue);
      expect(reportsDir.path, p.join(tempRoot.path, 'IQ POS', 'Reports'));
      expect(File(first.pdfPath).existsSync(), isTrue);
      expect(first.pdfFileName, 'Todays_Report_2026-01-01_to_2026-01-15_2026-02-01_10-00-00.pdf');
      expect(
        File(p.join(reportsDir.path, TodayReportStorage.latestDataFileName)).existsSync(),
        isTrue,
      );

      final second = await TodayReportStorage.instance.saveGeneratedReport(
        jobId: 11,
        startDate: '2026-01-10',
        endDate: '2026-01-25',
        pdfBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 2]),
        summary: _sampleSummaryPayload(grossSales: 2222.0, totalCollection: 2400.0),
        timestamp: DateTime(2026, 2, 1, 10, 5, 0),
      );

      // Both timestamped PDFs coexist without deleting older ones
      expect(File(first.pdfPath).existsSync(), isTrue);
      expect(File(second.pdfPath).existsSync(), isTrue);

      final loaded = await TodayReportStorage.instance.readLatestReportData();
      expect(loaded, isNotNull);
      expect(loaded!.jobId, 11);
      expect(loaded.summary['gross_sales'], 2222.0);

      await TodayReportStorage.instance.clearLatestReportData();
      expect(await TodayReportStorage.instance.readLatestReportData(), isNull);
      expect(
        File(p.join(reportsDir.path, TodayReportStorage.latestDataFileName)).existsSync(),
        isFalse,
      );
      // Timestamped PDFs stay intact after clearing Latest_Report_Data.json
      expect(File(first.pdfPath).existsSync(), isTrue);
      expect(File(second.pdfPath).existsSync(), isTrue);
    });
  });

  group('POS Frontend Today Report Background Lifecycle (UI + E2E State)', () {
    testWidgets(
      'popup >10 days, lock other reports, survive navigation, persist banner, View/View PDF, Scenario 3 & Scenario 4',
      (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1600, 1000);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Large poll interval so polling happens deterministically via pollStatusOnce()
        TodayReportBackgroundService.instance.pollInterval = const Duration(seconds: 60);

        final recordedRequests = <String>[];
        var nextJobId = 41;
        var currentJobStatus = 'Processing';
        var currentJobProgress = 25;
        var currentJobGross = 9876.54;
        var currentJobCollection = 9942.04;

        final mockHttp = MockClient((req) async {
          recordedRequests.add('${req.method} ${req.url.path}');
          if (req.url.path == '/api/reports/today') {
            return http.Response(jsonEncode(_sampleTodayEndpointPayload()), 200);
          }
          if (req.url.path == '/api/reports/products') {
            return http.Response(
              jsonEncode({'success': true, 'categories': const [], 'summary': const {}}),
              200,
            );
          }
          if (req.url.path == '/api/reports/category') {
            return http.Response(
              jsonEncode({'success': true, 'categories': const [], 'summary': const {}}),
              200,
            );
          }
          if (req.url.path == '/api/reports/hourly') {
            return http.Response(
              jsonEncode({'success': true, 'hours': const [], 'summary': const {}}),
              200,
            );
          }
          if (req.url.path == '/api/terminals') {
            return http.Response(jsonEncode({'success': true, 'terminals': const []}), 200);
          }
          if (req.method == 'POST' && req.url.path == '/api/reports/today/generate') {
            nextJobId += 1;
            return http.Response(
              jsonEncode({
                'success': true,
                'job': {
                  'id': nextJobId,
                  'status': currentJobStatus,
                  'progress': currentJobProgress,
                },
              }),
              202,
            );
          }
          final statusMatch = RegExp(r'^/api/reports/today/generated/(\d+)$').firstMatch(req.url.path);
          if (req.method == 'GET' && statusMatch != null) {
            final jid = int.parse(statusMatch.group(1)!);
            return http.Response(
              jsonEncode({
                'success': true,
                'job': {
                  'id': jid,
                  'status': currentJobStatus,
                  'progress': currentJobProgress,
                },
              }),
              200,
            );
          }
          final dlMatch =
              RegExp(r'^/api/reports/today/generated/(\d+)/download$').firstMatch(req.url.path);
          if (req.method == 'GET' && dlMatch != null) {
            return http.Response.bytes([0x25, 0x50, 0x44, 0x46, 0x2D], 200);
          }
          final dataMatch =
              RegExp(r'^/api/reports/today/generated/(\d+)/data$').firstMatch(req.url.path);
          if (req.method == 'GET' && dataMatch != null) {
            final jid = int.parse(dataMatch.group(1)!);
            return http.Response(
              jsonEncode({
                'success': true,
                'job_id': jid,
                'report_type': 'today',
                'start_date': '2026-01-01',
                'end_date': '2026-01-15',
                'completed_at': '2026-01-15T23:00:00.000Z',
                'data': {
                  'summary': _sampleSummaryPayload(
                    grossSales: currentJobGross,
                    totalCollection: currentJobCollection,
                    shiftNumber: 'BG-$jid',
                  ),
                },
              }),
              200,
            );
          }
          return http.Response('Not found: ${req.url.path}', 404);
        });

        ReportService.instance.client = mockHttp;
        TodayReportBackgroundService.instance.client = mockHttp;

        await tester.pumpWidget(const MaterialApp(home: MainScreen()));
        await _pumpFrames(tester);

        Future<void> navigateToReports() async {
          await tester.tap(find.byTooltip('Settings menu'));
          await _pumpFrames(tester);
          await tester.tap(find.text('Reports').last);
          await _pumpFrames(tester);
        }

        // Navigate to Reports
        await navigateToReports();
        expect(find.byType(ReportsScreen), findsOneWidget);

        // Open Date Range Picker -> choose 14 Days (15 inclusive days > 10) -> Apply
        Future<void> select14DaysRange() async {
          await tester.tap(find.byKey(const ValueKey('reports_date_range_selector')));
          await _pumpFrames(tester);
          await tester.tap(find.text('14 Days'));
          await _pumpFrames(tester);
          await tester.tap(find.text('Apply'));
          await _pumpFrames(tester);
        }

        await select14DaysRange();

        // Confirmation dialog appears with exact wording
        expect(find.byKey(const Key('reports_over_10_days_dialog')), findsOneWidget);
        expect(
          find.text(
            'The selected date range is more than 10 days. The report will be generated in the background. We will notify you once it is completed.',
          ),
          findsOneWidget,
        );

        // Cancel leaves state untouched and does not POST /generate
        await tester.tap(find.byKey(const Key('bg_report_confirm_cancel_btn')));
        await _pumpFrames(tester);
        expect(find.byKey(const Key('reports_over_10_days_dialog')), findsNothing);
        expect(
          recordedRequests.where((r) => r == 'POST /api/reports/today/generate').length,
          0,
        );

        // Select 14 Days again and tap Proceed
        await select14DaysRange();
        expect(find.byKey(const Key('reports_over_10_days_dialog')), findsOneWidget);

        await _tapAndFlushIo(
          tester,
          find.byKey(const Key('bg_report_confirm_proceed_btn')),
        );

        expect(
          recordedRequests.where((r) => r == 'POST /api/reports/today/generate').length,
          1,
        );
        expect(TodayReportBackgroundService.instance.isGenerating, isTrue);
        expect(find.byKey(const Key('reports_bg_generation_loader')), findsOneWidget);

        // Other report types must be locked while Today's Report is generating
        final reqCountBeforeTaps = recordedRequests.length;
        await tester.tap(find.text('Product Report').first, warnIfMissed: false);
        await tester.tap(find.text('Category Report').first, warnIfMissed: false);
        await tester.tap(find.text('Hourly Report').first, warnIfMissed: false);
        await _pumpFrames(tester);
        expect(recordedRequests.length, reqCountBeforeTaps);
        expect(find.byKey(const Key('reports_bg_generation_loader')), findsOneWidget);

        // Navigate away to Dine In while generating
        await tester.ensureVisible(find.text('Dine In').first);
        await tester.tap(find.text('Dine In').first);
        await _pumpFrames(tester);
        expect(find.byType(ReportsScreen), findsNothing);

        // Poll once while still Processing -> stays generating, zero duplicate /generate calls
        await tester.runAsync(() => TodayReportBackgroundService.instance.pollStatusOnce());
        await _pumpFrames(tester);
        expect(TodayReportBackgroundService.instance.isGenerating, isTrue);
        expect(
          recordedRequests.where((r) => r == 'POST /api/reports/today/generate').length,
          1,
        );

        // Return to Reports -> loader state restored without restarting generation
        await navigateToReports();
        expect(find.byKey(const Key('reports_bg_generation_loader')), findsOneWidget);
        expect(
          recordedRequests.where((r) => r == 'POST /api/reports/today/generate').length,
          1,
        );

        // Switch back to Dine In, then complete server job 42
        await tester.ensureVisible(find.text('Dine In').first);
        await tester.tap(find.text('Dine In').first);
        await _pumpFrames(tester);

        currentJobStatus = 'Completed';
        currentJobProgress = 100;
        await tester.runAsync(() => TodayReportBackgroundService.instance.pollStatusOnce());
        await _pumpFrames(tester);

        // Top notification banner shows across screens with View, View PDF, Close
        expect(find.byKey(const Key('today_report_top_notification_banner')), findsOneWidget);
        expect(find.byKey(const Key('today_report_banner_view_btn')), findsOneWidget);
        expect(find.byKey(const Key('today_report_banner_view_pdf_btn')), findsOneWidget);
        expect(find.byKey(const Key('today_report_banner_close_btn')), findsOneWidget);

        // Advances time >12s to verify banner persists until View or Close (no auto-dismiss)
        await tester.pump(const Duration(seconds: 20));
        expect(find.byKey(const Key('today_report_top_notification_banner')), findsOneWidget);

        // Verify Latest_Report_Data.json & timestamped PDF saved inside IQ POS/Reports/
        final reportsDir =
            Directory(p.join(tempRoot.path, ExportStorage.appFolder, 'Reports'));
        final latestJsonFile = File(p.join(reportsDir.path, TodayReportStorage.latestDataFileName));
        expect(latestJsonFile.existsSync(), isTrue);
        final firstPdfPath = TodayReportBackgroundService.instance.completedReport!.pdfPath;
        expect(File(firstPdfPath).existsSync(), isTrue);

        // Scenario 2: Click View -> opens Reports displaying Latest_Report_Data.json locally without hitting /api/reports/today again
        final todayEndpointCallsBeforeView =
            recordedRequests.where((r) => r == 'GET /api/reports/today').length;

        await _tapAndFlushIo(
          tester,
          find.byKey(const Key('today_report_banner_view_btn')),
        );

        expect(find.byKey(const Key('today_report_top_notification_banner')), findsNothing);
        expect(find.byType(ReportsScreen), findsOneWidget);
        expect(find.textContaining('9876.54'), findsWidgets);
        expect(find.textContaining('9942.04'), findsWidgets);
        expect(
          recordedRequests.where((r) => r == 'GET /api/reports/today').length,
          todayEndpointCallsBeforeView,
        );

        // Report types are re-enabled after completion
        await tester.tap(find.text('Product Report').first);
        await _pumpFrames(tester);
        expect(recordedRequests.contains('GET /api/reports/products'), isTrue);

        // Scenario 3: Navigate away from Reports after viewing -> clears Latest_Report_Data.json, keeps PDF
        await tester.ensureVisible(find.text('Dine In').first);
        await _tapAndFlushIo(tester, find.text('Dine In').first);

        expect(latestJsonFile.existsSync(), isFalse);
        expect(File(firstPdfPath).existsSync(), isTrue);
        expect(TodayReportBackgroundService.instance.status, TodayReportBgStatus.idle);

        // Return to Reports -> stale background report is no longer shown
        await navigateToReports();
        expect(find.textContaining('9876.54'), findsNothing);
        expect(find.byKey(const Key('reports_bg_ready_card')), findsNothing);

        // Trigger another background job (43) directly -> test View PDF from notification banner
        currentJobStatus = 'Completed';
        currentJobProgress = 100;
        currentJobGross = 5555.00;
        currentJobCollection = 5620.50;

        await tester.ensureVisible(find.text('Dine In').first);
        await tester.tap(find.text('Dine In').first);
        await _pumpFrames(tester);

        await tester.runAsync(() async {
          await TodayReportBackgroundService.instance.startGeneration(
            startDate: DateTime(2026, 2, 1),
            endDate: DateTime(2026, 2, 15),
          );
        });
        await _pumpFrames(tester);
        expect(find.byKey(const Key('today_report_top_notification_banner')), findsOneWidget);

        final secondPdfPath = TodayReportBackgroundService.instance.completedReport!.pdfPath;
        expect(File(secondPdfPath).existsSync(), isTrue);
        expect(File(firstPdfPath).existsSync(), isTrue); // Old PDF kept!

        final generateCallsBeforePdfView =
            recordedRequests.where((r) => r == 'POST /api/reports/today/generate').length;
        await _tapAndFlushIo(
          tester,
          find.byKey(const Key('today_report_banner_view_pdf_btn')),
        );

        expect(find.byType(PdfViewerScreen), findsOneWidget);
        expect(find.text('Back to POS'), findsWidgets);
        expect(
          recordedRequests.where((r) => r == 'POST /api/reports/today/generate').length,
          generateCallsBeforePdfView,
        );

        // Close PdfViewerScreen
        await tester.tap(find.text('Back to POS').first);
        await _pumpFrames(tester);
        expect(find.byType(PdfViewerScreen), findsNothing);

        // Scenario 4: Click Close on notification -> deletes Latest_Report_Data.json, removes banner, clears report
        expect(latestJsonFile.existsSync(), isTrue);
        await _tapAndFlushIo(
          tester,
          find.byKey(const Key('today_report_banner_close_btn')),
        );

        expect(find.byKey(const Key('today_report_top_notification_banner')), findsNothing);
        expect(latestJsonFile.existsSync(), isFalse);
        expect(TodayReportBackgroundService.instance.status, TodayReportBgStatus.idle);
        expect(File(firstPdfPath).existsSync(), isTrue);
        expect(File(secondPdfPath).existsSync(), isTrue);

        // Navigate to Reports -> dismissed background report cannot be viewed
        await navigateToReports();
        expect(find.textContaining('5555.00'), findsNothing);
        expect(find.byKey(const Key('reports_bg_ready_card')), findsNothing);

        tester.takeException();
      },
    );
  });
}
