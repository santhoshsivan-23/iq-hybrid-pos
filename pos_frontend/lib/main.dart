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
import 'services/socket_service.dart';
import 'services/sync/local_sync_server.dart';
import 'services/sync/peer_mesh_sync_service.dart';
import 'services/sync/udp_discovery_server.dart';
import 'services/terminal_service.dart';
import 'state/floor_plan_state.dart';
import 'state/product_catalog.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Enable immersive sticky full-screen mode when the app launches:
  // Hides the Android status bar and navigation bar by default, while allowing
  // them to temporarily appear via system edge-swipe gestures and auto-hide afterward.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  // Initialize Local SQLite Database
  await DatabaseService.instance.init();

  // Start Primary POS Local IP Sync Server, UDP Discovery Responder, and Peer Mesh Sync
  await LocalSyncServer.instance.start(port: 8080);
  await UdpDiscoveryServer.instance.start(wsPort: 8080);
  await PeerMeshSyncService.instance.start();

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
