import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'constants/app_constants.dart';
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'screens/main_screen.dart';
import 'screens/terminal_selection_screen.dart';
import 'data/database_service.dart';
import 'services/auth_service.dart';
import 'services/kitchen_auto_print.dart';
import 'services/notification_center.dart';
import 'services/receipt_auto_print.dart';
import 'services/settings_service.dart';
import 'services/terminal_service.dart';
import 'state/floor_plan_state.dart';
import 'state/product_catalog.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Apply Android system header & footer setting based on user SharedPreferences preference:
  final hideHeaderFooter = await SettingsService.instance.getHideHeaderFooter();
  await SettingsService.applyHeaderFooterSetting(hideHeaderFooter);

  // Initialize Local SQLite Database
  await DatabaseService.instance.init();

  final isLoggedIn = await AuthService.instance.isLoggedIn();
  final terminal = await TerminalService.instance.loadStoredTerminal();

  final String initialRoute;
  if (!isLoggedIn) {
    initialRoute = '/login';
  } else if (terminal == null) {
    initialRoute = '/terminal';
  } else {
    initialRoute = '/main';
    KitchenAutoPrint.instance.start();
    ReceiptAutoPrint.instance.start();
    await NotificationCenter.instance.start();

    unawaited(ProductCatalog.instance.ensureLoaded());
    unawaited(FloorPlanState.instance.ensureLoaded());
  }

  runApp(POSApp(initialRoute: initialRoute));
}

class POSApp extends StatelessWidget {
  final String initialRoute;
  const POSApp({super.key, required this.initialRoute});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'IQ Pos',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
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
      initialRoute: initialRoute,
      routes: {
        '/login': (_) => const LoginScreen(),
        '/register': (_) => const RegisterScreen(),
        '/terminal': (_) => const TerminalSelectionScreen(),
        '/main': (_) => const MainScreen(),
      },
    );
  }

  ThemeData _buildTheme() {
    final base = ThemeData.dark();
    return base.copyWith(
      scaffoldBackgroundColor: AppConstants.backgroundDark,
      colorScheme: const ColorScheme.dark(
        primary: AppConstants.primary,
        secondary: AppConstants.accent,
        surface: AppConstants.surfaceDark,
        error: AppConstants.error,
      ),
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
        bodyColor: AppConstants.textPrimary,
        displayColor: AppConstants.textPrimary,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppConstants.inputFill,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: AppConstants.surfaceDark,
        contentTextStyle: TextStyle(color: AppConstants.textPrimary),
      ),
    );
  }
}
