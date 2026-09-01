import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'constants/app_constants.dart';
import 'data/database_service.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/terminal_selection_screen.dart';
import 'services/auth_service.dart';
import 'services/pos_service.dart';
import 'services/sync/local_sync_client.dart';
import 'state/product_catalog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Sub Terminal SQLite Database
  await DatabaseService.instance.init();

  // Start Local Sync Client (auto UDP discovery + WebSocket connection + offline queue)
  await LocalSyncClient.instance.init();

  final isLoggedIn = await AuthService.instance.isLoggedIn();
  final terminal = await PosService.instance.loadStoredTerminal();

  final String initialRoute;
  if (!isLoggedIn) {
    initialRoute = '/login';
  } else if (terminal == null) {
    initialRoute = '/terminal';
  } else {
    initialRoute = '/home';
    unawaited(ProductCatalog.instance.ensureLoaded());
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
