import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'constants/app_constants.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/terminal_selection_screen.dart';
import 'services/auth_service.dart';
import 'services/pos_service.dart';
import 'services/settings_service.dart';
import 'state/floor_plan_state.dart';
import 'state/menu_layout_preference.dart';
import 'state/product_catalog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await MenuLayoutPreference.instance.ensureLoaded();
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

      // Immediately hydrate stored settings and refresh in background so the
      // latest Tax Group, Normal Tax, and Round-Off rules are ready.
      await SettingsService.instance.ensureLoaded();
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
