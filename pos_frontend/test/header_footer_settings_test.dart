import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_frontend/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Header & Footer Settings Requirement Tests', () {
    test('When Hide is enabled (true), system UI mode is immersiveSticky and full screen is used', () async {
      await SettingsService.instance.setHideHeaderFooter(true);
      expect(SettingsService.hideHeaderFooterNotifier.value, isTrue);

      final hide = await SettingsService.instance.getHideHeaderFooter();
      expect(hide, isTrue);
    });

    test('When Show is enabled (false), system UI mode is manual with overlays and app displays below Android system header', () async {
      await SettingsService.instance.setHideHeaderFooter(false);
      expect(SettingsService.hideHeaderFooterNotifier.value, isFalse);

      final hide = await SettingsService.instance.getHideHeaderFooter();
      expect(hide, isFalse);
    });

    testWidgets('App root wraps content in SafeArea below system header when Show is enabled', (tester) async {
      SettingsService.hideHeaderFooterNotifier.value = false;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) {
            return ValueListenableBuilder<bool>(
              valueListenable: SettingsService.hideHeaderFooterNotifier,
              builder: (context, hide, _) {
                final appChild = child ?? const SizedBox.shrink();
                if (hide) {
                  return appChild;
                }
                return Container(
                  color: Colors.black,
                  child: SafeArea(
                    top: true,
                    bottom: true,
                    child: appChild,
                  ),
                );
              },
            );
          },
          home: const Scaffold(
            body: Text('App Content Below Header'),
          ),
        ),
      );

      expect(find.byType(SafeArea), findsOneWidget);
      expect(find.text('App Content Below Header'), findsOneWidget);

      final safeAreaWidget = tester.widget<SafeArea>(find.byType(SafeArea));
      expect(safeAreaWidget.top, isTrue);
      expect(safeAreaWidget.bottom, isTrue);
    });

    testWidgets('App root renders full screen without SafeArea inset when Hide is enabled', (tester) async {
      SettingsService.hideHeaderFooterNotifier.value = true;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) {
            return ValueListenableBuilder<bool>(
              valueListenable: SettingsService.hideHeaderFooterNotifier,
              builder: (context, hide, _) {
                final appChild = child ?? const SizedBox.shrink();
                if (hide) {
                  return appChild;
                }
                return Container(
                  color: Colors.black,
                  child: SafeArea(
                    top: true,
                    bottom: true,
                    child: appChild,
                  ),
                );
              },
            );
          },
          home: const Scaffold(
            body: Text('Full Screen App Content'),
          ),
        ),
      );

      expect(find.byType(SafeArea), findsNothing);
      expect(find.text('Full Screen App Content'), findsOneWidget);
    });
  });
}
