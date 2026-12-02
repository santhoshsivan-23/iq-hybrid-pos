import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'constants/app_constants.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/terminal_selection_screen.dart';
import 'services/auth_service.dart';
import 'services/pos_service.dart';
import 'state/product_catalog.dart';

import 'services/image_sync_service.dart';
import 'services/settings_service.dart';
import 'state/floor_plan_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ImageSyncService.instance.initialize();

  final isLoggedIn = await AuthService.instance.isLoggedIn();
  final terminal = await PosService.instance.loadStoredTerminal();

  // A session without a terminal resumes at the picker. Every order this app
  // sends is stamped with its terminal, so there is nothing useful to do until
  // the device knows which station it is.
  final String initialRoute;
  if (!isLoggedIn) {
    initialRoute = '/login';
  } else if (terminal == null) {
    initialRoute = '/terminal';
  } else {
    final cashStatus = await PosService.instance.checkCashRegisterStatus(terminalId: terminal.id);
    if (cashStatus['requestSucceeded'] == true && cashStatus['isOpen'] != true) {
      await PosService.instance.clearTerminal();
      initialRoute = '/terminal';
    } else {
      initialRoute = '/home';
      await SettingsService.instance.ensureMultiTaxCacheLoaded();

      // Deliberately not awaited. The stored catalogue is read while the first
      // frame is drawn, so the first table a waiter opens shows a menu instead of
      // a spinner — but a slow disk, or an empty cache that has to download 5,000
      // products over the restaurant's wifi, must never stand between a waiter
      // and a running app.
      unawaited(SettingsService.instance.syncSettings());
      unawaited(FloorPlanState.instance.syncTableStatusesOnLaunch());
      unawaited(ProductCatalog.instance.ensureLoaded());
    }
  }

  runApp(MobilePosApp(initialRoute: initialRoute));
}

class MobilePosApp extends StatelessWidget {
  final String initialRoute;
  const MobilePosApp({super.key, required this.initialRoute});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'IQ POS Mobile',
      debugShowCheckedModeBanner: false,
      theme: _theme(),
      initialRoute: initialRoute,
      routes: {
        '/login': (_) => const LoginScreen(),
        '/terminal': (_) => const TerminalSelectionScreen(),
        '/home': (_) => const HomeScreen(),
      },
    );
  }

  ThemeData _theme() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: AppConstants.background,
      colorScheme: base.colorScheme.copyWith(
        primary: AppConstants.green,
        secondary: AppConstants.indigo,
        surface: AppConstants.surface,
        error: AppConstants.red,
      ),
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
        bodyColor: AppConstants.textDark,
        displayColor: AppConstants.textDark,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppConstants.surface,
        foregroundColor: AppConstants.textDark,
        elevation: 0,
        scrolledUnderElevation: 0.5,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
